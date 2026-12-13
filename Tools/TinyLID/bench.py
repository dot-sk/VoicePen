"""Private offline benchmark. Run from repository root."""
import ctypes as c
import gzip
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import sys
import time
import zlib

import numpy as np

sys.path.insert(0, 'Tools/ASRQuality')
from asr_dataset import wav_contents

work = Path('.local/lid')
support = Path.home() / 'Library/Application Support'
durations = [.4, .5, .75, 1, 1.5, 2, 3, 5, 10, 'full']
ptr = c.c_void_p
clock = time.perf_counter


def select():
    archive = Path('.local/asr-quality/archive27')
    seen = set()
    counts = {}
    rows = []
    def add(path, text, source, times):
        if not path.is_file():
            return
        ru = len(re.findall('[а-яё]', text.lower()))
        en = len(re.findall('[a-z]', text.lower()))
        if ru >= 3 and ru > en:
            label = 'ru'
        elif not ru and en >= 3:
            label = 'en'
        else:
            return
        info, pcm = wav_contents(path)
        if (info['encoding'], info['sample_rate'], info['channels']) != (3, 16000, 1):
            return
        mixed = bool(ru and en)
        key = (label, mixed, info['duration'] < 3)
        if source != 'archive' and counts.get(key, 0) >= (70 if label == 'en' else 35):
            return
        digest = hashlib.sha256(pcm).hexdigest()
        if digest in seen:
            return
        seen.add(digest)
        counts[key] = counts.get(key, 0) + 1
        rows.append(dict(path=str(path), sha=digest, label=label, mixed=mixed, source=source,
                         asr=times.get('transcription'), release=times.get('releaseToInsertion')))
    for e in json.loads((archive/'archive.json').read_text())['entries']:
        add(archive/e['audio'], e['reference'], 'archive', {})
    for name in ['VoicePen', 'VoicePen Dev']:
        db = sqlite3.connect((support/name/'VoicePen.sqlite').as_uri()+'?mode=ro', uri=True)
        for path, text, blob, fmt, times in db.execute("""
            SELECT url, raw_text, raw_text_compressed, text_storage_format, timings_json
            FROM voice_history v JOIN archived_audio_links a ON a.owner_id=v.id
            WHERE owner_kind='voice_history' ORDER BY v.created_at DESC, v.id, url"""):
            path = Path(path)
            if path.resolve().is_relative_to(support/name/'Saved Recordings'):
                add(path, zlib.decompress(blob).decode() if fmt=='zlib' else text, name, json.loads(times or '{}'))
    print(counts)
    with (work/'sample.json').open('x') as out:
        json.dump(rows, out)


def recordings():
    for i, row in enumerate(json.loads((work/'sample.json').read_text())):
        _, pcm = wav_contents(row['path'])
        assert hashlib.sha256(pcm).hexdigest() == row['sha']
        yield i, np.frombuffer(pcm, np.float32)


def whisper(name="whisper", limit=None):
    w = c.CDLL('/opt/homebrew/lib/libwhisper.dylib')
    c.CDLL("/opt/homebrew/lib/libggml.dylib").ggml_backend_load_all_from_path(b"/opt/homebrew/opt/ggml/libexec")
    w.whisper_init_from_file.restype = ptr
    w.whisper_lang_str.restype = c.c_char_p
    start = clock()
    ctx = ptr(w.whisper_init_from_file(bytes(support/'VoicePen/Models/ggml-large-v3-turbo-q5_0/ggml-large-v3-turbo-q5_0.bin')))
    assert ctx.value
    print('load', clock()-start, flush=True)
    probs = np.empty(w.whisper_lang_max_id()+1, np.float32)
    with (work/(name+'.jsonl')).open('w') as out:
        for i, x in recordings():
            if limit is not None and i >= limit:
                break
            for d in ['full', 1, 2]:
                if d != 'full' and (i % 5 or len(x) < d*16000):
                    continue
                audio = x[:480000 if d=='full' else d*16000]
                start = clock()
                assert w.whisper_pcm_to_mel(ctx, ptr(audio.ctypes.data), len(audio), 4) == 0
                best = w.whisper_lang_auto_detect(ctx, 0, 4, ptr(probs.ctypes.data))
                elapsed = (clock()-start)*1000
                assert best >= 0
                print(json.dumps([i,d,w.whisper_lang_str(best).decode(),float(probs[best]),elapsed]), file=out, flush=True)
    w.whisper_free(ctx)


def speech(x):
    if not len(x):
        return x
    power = np.add.reduceat(x*x, np.arange(0, len(x), 480))
    power[:-1] /= 480
    power[-1] /= (len(x)-1)%480+1
    energy = 10*np.log10(power+1e-12)
    active = energy > max(-55, np.sort(energy)[len(energy)//10]+12)
    keep = np.convolve(np.pad(active, 7), np.ones(15), 'valid') > 0
    return x[np.repeat(keep, 480)[:len(x)]]


def detector(path, library="liblid.dylib"):
    lib = c.CDLL(str(work/library))
    lib.tinylid_load.restype = ptr
    lib.tinylid_language.restype = c.c_char_p
    start = clock()
    data = gzip.decompress(Path(path).read_bytes())
    unpack = clock()
    h = ptr(lib.tinylid_load(data, c.c_size_t(len(data))))
    assert h.value
    print('bytes, unpack ms, load ms',len(data),(unpack-start)*1000,(clock()-unpack)*1000)
    codes = [lib.tinylid_language(h,i).decode() for i in range(lib.tinylid_num_languages(h))]
    print(codes,flush=True)
    p = np.empty(len(codes), np.float32)
    def predict(x):
        if not len(x):
            return ['empty',0,0,0]
        start = clock()
        cpu = time.process_time()
        status = lib.tinylid_predict(h, ptr(x.ctypes.data), c.c_size_t(min(len(x),480000)),16000,0,ptr(p.ctypes.data))
        cpu = (time.process_time()-cpu)*1000
        elapsed = (clock()-start)*1000
        assert status == 0 and np.isfinite(p).all() and abs(p.sum()-1)<1e-4
        return [codes[p.argmax()],float(p.max()),elapsed,cpu]
    return predict, lambda: lib.tinylid_free(h)


def run(model, name, library="liblid.dylib", variants="ABCD"):
    predict, close = detector(model, library)
    rn = c.CDLL(str(work/'rn.dylib'))
    print('silence',predict(np.zeros(32000,np.float32)),flush=True)
    with (work/(name+'.jsonl')).open('w') as out:
        for i,x in recordings():
            x = np.clip(x,-1,1)
            y = np.empty_like(x)
            start = clock()
            if "B" in variants or "D" in variants:
                assert rn.denoise(ptr(x.ctypes.data),len(x),ptr(y.ctypes.data),b'VoicePen/Resources/rnnoise-model-v0.2.bin') == 0
            denoise_ms = (clock()-start)*1000
            for d in durations:
                if d != 'full' and len(x)<d*16000:
                    continue
                n = len(x) if d=='full' else int(d*16000)
                for k, audio in zip('ABCD',[x[:n],y[:n],x[:n],y[:n]]):
                    if k not in variants:
                        continue
                    start = clock()
                    if k in 'CD':
                        audio = speech(audio)
                    prep = (clock()-start)*1000
                    print(json.dumps([i,d,k,len(audio)/16000,*predict(audio),prep,denoise_ms]),file=out)
            out.flush()
    close()


def trimmed(model):
    predict, close = detector(model)
    trim = c.CDLL(str(work/'trim.dylib')).trim
    trim.restype = c.c_long
    with (work/'trim.jsonl').open('w') as out:
        for i,x in recordings():
            x = np.clip(x,-1,1)
            for d in durations:
                if d != 'full' and len(x)<d*16000:
                    continue
                n = len(x) if d=='full' else int(d*16000)
                offset = c.c_long()
                start = clock()
                count = trim(ptr(x.ctypes.data),c.c_long(n),c.byref(offset))
                audio = x[offset.value:offset.value+count]
                prep = (clock()-start)*1000
                print(json.dumps([i,d,'E',count/16000,*predict(audio),prep,0]),file=out)
            out.flush()
    close()


if __name__ == '__main__':
    if not __debug__:
        raise RuntimeError("Run without -O to keep fixture checks enabled")
    commands = {"select": select, "whisper": whisper, "run": run, "trim": trimmed}
    commands[sys.argv[1]](*sys.argv[2:])
