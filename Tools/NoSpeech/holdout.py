"""One evaluation on the remaining local history. No transcription content is read."""
from private import sample, short, hashlib, Path, sqlite3, wav_contents, np
from study import silero, work, prepare, vad, json


def remaining():
    seen = {r['sha'] for r in sample}
    seen.update(hashlib.sha256(x.tobytes()).hexdigest() for _,x in short())
    for name in ['VoicePen','VoicePen Dev']:
        root = Path.home()/'Library/Application Support'/name
        db = sqlite3.connect((root/'VoicePen.sqlite').as_uri()+'?mode=ro',uri=True)
        for path, in db.execute("""SELECT url FROM voice_history v JOIN archived_audio_links a ON owner_id=id
              WHERE owner_kind='voice_history' AND status='insertAttempted' AND length(trim(raw_text))>0
              ORDER BY v.created_at, v.id, url"""):
            file = Path(path)
            if not file.is_file() or not file.resolve().is_relative_to(root/'Saved Recordings'):
                continue
            info,pcm = wav_contents(file)
            digest=hashlib.sha256(pcm).hexdigest()
            if digest in seen or info['duration']<.4 or (info['encoding'],info['channels'],info['sample_rate'])!=(3,1,16000):
                continue
            seen.add(digest)
            yield np.frombuffer(pcm,'f')


if __name__=='__main__':
    silero()
    with (work/'holdout.jsonl').open('w') as f:
        for i,x in enumerate(remaining()):
            y,_,row=prepare(x)
            row.update(i=i,duration=len(x)/16000,clarity=vad(y))
            print(json.dumps(row),file=f,flush=True)
