"""Private, offline experiment. Only numeric decisions are written."""
import atexit
import csv
import ctypes as c
import json
from pathlib import Path
import subprocess
import sys
import time

import numpy as np

work = Path('.local/no-speech')
if not __debug__:
    raise RuntimeError('Run without -O')
signal = c.CDLL(str(work/'signal.dylib'))
native = c.CDLL(str(work/'detectors.dylib'))
atexit.register(native.close_models)
native.asr.restype = c.c_char_p
ptr = c.c_void_p
clock = time.perf_counter


def environment():
    with (work/'esc/esc50.csv').open() as meta:
        for row in csv.DictReader(meta):
            file = work/'esc'/row['filename']
            if file.is_file():
                cache = file.with_suffix('.f32')
                if cache.is_file():
                    pcm = cache.read_bytes()
                else:
                    pcm = subprocess.check_output(['ffmpeg','-nostdin','-v','error','-i',file,
                                                   '-ac','1','-ar','16000','-f','f32le','-'])
                    cache.write_bytes(pcm)
                x = np.frombuffer(pcm,'f')
                assert len(x)==80000
                yield row['category'],x


def prepare(x):
    assert x.dtype==np.float32 and x.flags.c_contiguous and np.isfinite(x).all()
    y = np.empty_like(x)
    a = np.zeros(4,np.int64)
    signal.prepare_audio(ptr(x.ctypes.data),c.c_long(len(x)),ptr(y.ctypes.data),ptr(a.ctypes.data))
    tg, adaptive, start, end = map(int,a)
    return y, y[start:end], dict(tg=tg,adaptive=adaptive,current=int(end>start))


def vad(x):
    probs = np.zeros(len(x)//512+8,'f')
    t = clock()
    segments = native.score(ptr(x.ctypes.data),len(x),ptr(probs.ctypes.data),len(probs))
    elapsed = (clock()-t)*1000
    assert segments >= 0 and np.isfinite(probs).all()
    return dict(default=int(segments>0), peak=float(probs.max()), ms=elapsed,
                pair=float(np.minimum(probs[:-1],probs[1:]).max()))


def silero():
    start = clock()
    assert native.load_vad(b'VoicePen/Resources/ggml-silero-v6.2.0.bin')
    print('load ms', round((clock()-start)*1000,2),flush=True)


def decode(kind, denoise=False):
    models = [work/'turbo.bin', work/'turbo.bin',
              Path.home()/'Library/Application Support/VoicePen Dev/Models/gigaam-v4-e2e-rnnt-q8_0/gigaam-v4-e2e-rnnt-Q8_0.gguf',
              Path('.local/lid/ggml/en.gguf')]
    assert native.load_asr(bytes(models[kind]),int(kind<2))
    clips = environment()
    if denoise:
        from private import denoised
        clips = denoised(clips)
    name = ('rn_' if denoise else '') + f'asr{kind}.jsonl'
    with (work/name).open('w') as f:
        for i,(category,x) in enumerate(clips):
            _,audio,row = prepare(x)
            code = -1
            if len(audio):
                text = native.asr(ptr(audio.ctypes.data),len(audio),kind)
                code = -2 if text is None else signal.classify_text(text)
            print(json.dumps([i,category,code]),file=f,flush=True)


def run(group, clips):
    with (work/f'{group}.jsonl').open('w') as f:
        for i,(tag,x) in enumerate(clips):
            y,trim,row = prepare(x)
            row.update(i=i,tag=tag,duration=len(x)/16000,raw=vad(x),clarity=vad(y))
            print(json.dumps(row),file=f,flush=True)


if __name__ == '__main__':
    if sys.argv[1]=='asr':
        decode(int(sys.argv[2]), '--rn' in sys.argv)
    else:
        silero()
        run('esc',environment())
