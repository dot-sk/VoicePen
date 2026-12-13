"""Use archived PCM locally, never export samples, paths or recognized text."""
import hashlib
import sqlite3

from study import Path, c, json, np, ptr, run, silero, sys, work, environment
sys.path.insert(0,'Tools/ASRQuality')
from asr_dataset import wav_contents

sample = json.loads(Path('.local/lid/sample.json').read_text())


def archive():
    for row in sample:
        info,pcm = wav_contents(row['path'])
        assert hashlib.sha256(pcm).hexdigest()==row['sha']
        assert (info['encoding'],info['channels'],info['sample_rate'])==(3,1,16000)
        yield row['label'],np.frombuffer(pcm,'f')


def short():
    seen = {r['sha'] for r in sample}
    for name in ['VoicePen','VoicePen Dev']:
        root = Path.home()/'Library/Application Support'/name
        db = sqlite3.connect((root/'VoicePen.sqlite').as_uri()+'?mode=ro',uri=True)
        for path, in db.execute("""SELECT url FROM voice_history v JOIN archived_audio_links a ON owner_id=id
            WHERE owner_kind='voice_history' AND status='insertAttempted' AND duration<=2.1
            AND length(trim(raw_text))>0 ORDER BY v.created_at, v.id, url"""):
            file = Path(path)
            if not file.is_file() or not file.resolve().is_relative_to(root/'Saved Recordings'):
                continue
            info,pcm = wav_contents(file)
            digest = hashlib.sha256(pcm).hexdigest()
            if digest in seen or not .4<=info['duration']<=2 or (info['encoding'],info['channels'],info['sample_rate'])!=(3,1,16000):
                continue
            seen.add(digest)
            yield 'short',np.frombuffer(pcm,'f')


def scaled(x, db):
    return x * np.float32(10**(db/20)/max(1e-8,np.sqrt(np.mean(x*x))))


def mixed():
    noises = [(tag,x) for tag,x in environment() if tag in ('keyboard_typing','rain','vacuum_cleaner','wind')]
    for i,(_,src) in enumerate(archive()):
        x = src[:80000]
        tag,noise = noises[(17*i)%len(noises)]
        for snr in (15,5):
            y = scaled(x,-25) + scaled(noise[:len(x)],-25-snr)
            yield tag+str(snr),np.clip(y,-1,1)


def denoised(clips):
    lib = c.CDLL('.local/lid/rn.dylib')
    for tag,x in clips:
        y = np.empty_like(x)
        assert lib.denoise(ptr(x.ctypes.data),len(x),ptr(y.ctypes.data),b'VoicePen/Resources/rnnoise-model-v0.2.bin') == 0
        peak = np.max(np.abs(y))
        if peak>1:
            y *= .95/peak
        yield tag,y


if __name__=='__main__':
    if not __debug__:
        raise RuntimeError('Run without -O')
    silero()
    for group in sys.argv[1:]:
        factory = dict(original=archive,short=short,mix=mixed,
                       quiet=lambda: ((tag,scaled(x,-55)) for tag,x in archive()),
                       rn_esc=lambda: denoised(environment()),rn_short=lambda:denoised(short()),
                       rn_original=lambda:denoised(archive()),rn_mix=lambda:denoised(mixed()))
        run(group,factory[group]())
