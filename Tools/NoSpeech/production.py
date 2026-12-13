"""Recheck only the production dictation folder. Print aggregate counts, never paths or text."""
from collections import Counter
import sqlite3
import sys
from study import Path, np, prepare, vad, silero

sys.path.insert(0, 'Tools/ASRQuality')
from asr_dataset import wav_contents


def run():
    root = Path.home() / 'Library/Application Support/VoicePen'
    folder = root / 'Saved Recordings/Dictation'
    db = sqlite3.connect((root / 'VoicePen.sqlite').as_uri() + '?mode=ro', uri=True)
    linked = {Path(p) for p, in db.execute("""SELECT url FROM archived_audio_links a
        JOIN voice_history v ON a.owner_id=v.id WHERE a.owner_kind='voice_history'
        AND v.status='insertAttempted'""")}
    silero()
    totals = Counter()
    decisions = Counter()
    for path in sorted(folder.glob('*.wav')):
        if path.is_symlink() or not path.is_file():
            continue
        info, pcm = wav_contents(path)
        if (info['encoding'], info['channels'], info['sample_rate']) != (3, 1, 16000):
            totals['unsupported'] += 1
            continue
        source = np.frombuffer(pcm, 'f')
        if len(source) < 6400:
            totals['too short'] += 1
            continue
        group = ('inserted' if path in linked else 'other', 'short' if len(source) <= 32000 else 'long')
        processed, _, row = prepare(source)
        peak = vad(processed)['peak']
        totals[group] += 1
        decisions[group, row['current'], peak >= .5] += 1
    print(totals)
    print('group, RMS, Silero peak >= .5', decisions)


if __name__ == '__main__':
    run()
