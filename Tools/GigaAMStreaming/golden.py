"""Paired scoring of confirmed VoicePen exports. Only aggregate counts go to stdout."""
from collections import Counter, defaultdict
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

import numpy as np
import soundfile as sf
from compare import ROOT, rows

sys.path.insert(0, 'Vendor/transcribe-native/tools')
from evaluate import edit_metrics, normalizers

WEIGHTS = Path('.local/asr-quality/v4-probe/v4-Q8_0.gguf')


def group(entry):
    if entry['no_speech']:
        return 'silence'
    if re.search('[а-яё]', entry['reference'], re.I):
        tags = {t.casefold() for t in entry['tags']}
        return 'ru-tech' if tags & {'термины', 'ru-tech'} else 'ru'
    return 'en' if re.search('[a-z]', entry['reference'], re.I) else 'other'


def score(directory):
    snapshot = json.loads((directory/'dataset.json').read_text())
    identity = snapshot.pop('snapshot_id')
    canonical = json.dumps(snapshot, ensure_ascii=False, sort_keys=True, separators=(',', ':')).encode()
    if hashlib.sha256(canonical).hexdigest() != identity:
        raise ValueError('Snapshot identity mismatch')
    totals = defaultdict(Counter)
    normalize = normalizers()['base']
    env = dict(os.environ, VOICEPEN_CONTEXT_MS='320')
    env.pop('VOICEPEN_TRACE', None)
    with tempfile.TemporaryDirectory(dir=ROOT) as temp:
        pcm, result = Path(temp)/'input.pcm', Path(temp)/'result'
        for entry in snapshot['entries']:
            audio = (directory/entry['audio']).resolve()
            if not audio.is_relative_to(directory.resolve()) or hashlib.sha256(audio.read_bytes()).hexdigest() != entry['sha256']:
                raise ValueError('Unexpected audio')
            samples, rate = sf.read(audio, dtype='float32')
            if samples.ndim != 1 or rate != 16000 or not np.isfinite(samples).all():
                raise ValueError('Expected finite mono 16 kHz')
            samples.tofile(pcm)
            with result.open('wb') as out:
                subprocess.run([ROOT/'replay', WEIGHTS, pcm, '1600', 'batch'], check=True,
                               stdout=out, stderr=subprocess.DEVNULL, env=env)
            for run in rows(result):
                c = totals[group(entry),run['mode']]
                c['count'] += 1
                if entry['no_speech']:
                    c['false_positive'] += bool(run['text'].strip())
                    continue
                metrics = edit_metrics(entry['reference'], run['text'], normalize)
                for unit in ('word','character'):
                    c[unit] += metrics[unit]['denominator']
                    c[unit+'_errors'] += metrics[unit]['edits']
                for chunk in metrics['word']['alignments'][0]:
                    if chunk['type'] == 'delete':
                        c['start'] += chunk['ref_start_idx'] == 0
                        c['end'] += chunk['ref_end_idx'] == metrics['word']['denominator']
    for key,c in sorted(totals.items()):
        rates = [round(c[u+'_errors']/c[u],4) if c[u] else None for u in ('word','character')]
        print(*key, 'WER CER', *rates, dict(c))


if __name__ == '__main__':
    score(Path(sys.argv[1]))
