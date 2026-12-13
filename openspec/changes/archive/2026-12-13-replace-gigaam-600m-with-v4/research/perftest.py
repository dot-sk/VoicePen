"""Paired native Metal benchmark. Run from the repository root."""
import argparse
import json
import math
from pathlib import Path
import platform
import re
from statistics import median
import sys
import tempfile

import numpy as np
import soundfile as sf

ROOT = Path.cwd()
sys.path.insert(0, str(ROOT / 'Vendor/transcribe-native/tools'))
import evaluate
from prepare import sha256
from run import run

WORK = ROOT / '.local/asr-quality/v4-probe'
REVISION = '1690f28829bb5690de013b5b9b9d1c387b373209'
SOURCE = WORK / ('transcribe.cpp-' + REVISION)
SAMPLES = ['ru', 'ru-short', 'ru-long', 'jfk', 'dots']
LEGACY = 'gigaam-multilingual-600m-f16/gigaam-600m-F16.gguf'
DIGESTS = {
    '600M': '06b1224edb7eb9b9b797c5d25539b6aa852e6a069fbfdce706760a3135e26cae',
    'F16': '2316a5ed089c77567ad0efcb2a334d8af5ab043188f877d47d77b39464ecb39e',
    'Q8_0': 'debd6179b9948beba5c60c0944285e577f732610dd50dee1233884e4b46e3e29',
}


def parse_log(text, count):
    records = [json.loads(line) for line in text.splitlines()
               if line.startswith(('{"actual_backend"', '{"repeat"'))]
    if not records:
        raise ValueError('Missing backend')
    return validate_calls(records[0].get('actual_backend', ''), records[1:], count)


def validate_calls(backend, calls, count):
    if not re.fullmatch(r'MTL[0-9]+', backend):
        raise ValueError('Missing Metal backend')
    if [r['repeat'] for r in calls] != [0, 1, 2]:
        raise ValueError('Incomplete repeats')
    for row in calls:
        if row['status'] or row['sample_count'] != count:
            raise ValueError('Failed call or wrong input length')
        for field in ('native_wall_s', 'model_load_s', 'peak_rss_bytes', 'encode_ms', 'mel_ms', 'decode_ms'):
            if not math.isfinite(row[field]) or row[field] < 0 or (field == 'native_wall_s' and not row[field]):
                raise ValueError('Invalid timing or memory')
    if len({r['text'] for r in calls}) != 1 or not calls[0]['text'].strip():
        raise ValueError('Unstable or empty speech transcript')
    return backend, calls


def metrics(rows, norms):
    result = {}
    for name in norms:
        result[name] = {}
        for rate, unit in [('wer', 'word'), ('cer', 'character')]:
            counts = [row['scores'][name][unit] for row in rows]
            result[name][rate] = sum(c['edits'] for c in counts) / sum(c['denominator'] for c in counts)
    return result


def frozen_norms(pins):
    evaluate.verify_policy_digests(pins)
    return evaluate.normalizers()


def verified_entries(path, digest, count):
    entries = evaluate.verify_dataset(path, digest)
    if len(entries) != count or len({e['sha256'] for e in entries}) != count:
        raise ValueError('Incomplete or duplicate corpus')
    if any(not e['reference'].strip() for e in entries):
        raise ValueError('Missing reference')
    return entries


def verify_model(name, model):
    if sha256(model) != DIGESTS[name]:
        raise ValueError(f'Unexpected model digest for {name}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument('--public', action='store_true')
    source.add_argument('--dataset', type=Path)
    source.add_argument('--archive', type=Path, help='Diagnostic only, independent machine transcripts')
    parser.add_argument('--archive-sha256')
    parser.add_argument('--baseline', type=Path, default=Path.home() / 'Library/Application Support/VoicePen/Models' / LEGACY)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    out = args.output.resolve()
    if not out.is_relative_to(WORK.parent.resolve()):
        parser.error('Output must be private under .local/asr-quality')
    pins = json.loads((ROOT / 'Vendor/transcribe-native/pins.json').read_text())
    norms = {}
    dataset = args.dataset or args.archive
    if bool(args.archive) != bool(args.archive_sha256):
        parser.error('Archive diagnostics require --archive and --archive-sha256 together')
    if dataset:
        inputs = pins['evaluation_inputs']
        digest = args.archive_sha256 if args.archive else inputs['dataset_sha256']
        entries = verified_entries(dataset, digest, inputs['corpus_recordings'])
        norms = frozen_norms(pins)
        folder = dataset.parent
    else:
        folder = SOURCE / 'samples'
        entries = [{'id': name, 'audio': name + '.wav'} for name in SAMPLES]

    out.mkdir(parents=True, mode=0o700, exist_ok=False)
    report = dict(scope='public' if args.public else 'archive-diagnostic' if args.archive else 'frozen', platform=platform.platform(),
                  revision=REVISION, dataset_sha256=digest if dataset else None,
                  threads=4, warmup=1, repeats=3, models={}, samples=[])
    for name, digest in DIGESTS.items():
        client = WORK / ('old-client' if name == '600M' else 'v4-client')
        model = args.baseline if name == '600M' else WORK / f'v4-{name}.gguf'
        verify_model(name, model)
        report['models'][name] = dict(sha256=digest, bytes=model.stat().st_size, client_sha256=sha256(client))

    with (out / 'runs.jsonl').open('x') as runs:
        for i, entry in enumerate(entries):
            path = folder / entry['audio']
            audio, sr = sf.read(path, dtype='float32')
            if sr != 16000 or audio.ndim != 1 or not audio.size or not np.isfinite(audio).all():
                raise ValueError('Expected finite mono 16 kHz audio')
            sample = dict(id=entry['id'], sha256=sha256(path), seconds=len(audio)/sr, models={})
            with tempfile.NamedTemporaryFile(dir=out) as pcm:
                audio.tofile(pcm)
                pcm.flush()
                names = list(DIGESTS)
                for name in names[i % 3:] + names[:i % 3]:
                    client = WORK / ('old-client' if name == '600M' else 'v4-client')
                    model = args.baseline if name == '600M' else WORK / f'v4-{name}.gguf'
                    log = out / f'{i}-{name}.log'
                    run([client, model, pcm.name, '3'], log, 180)
                    backend, calls = parse_log(log.read_text(), len(audio))
                    for call in calls:
                        runs.write(json.dumps(dict(sample_id=entry['id'], model=name, **call), ensure_ascii=False)+'\n')
                    runs.flush()
                    wall = median(c['native_wall_s'] for c in calls)
                    scores = {key: evaluate.edit_metrics(entry['reference'], calls[0]['text'], norm)
                              for key, norm in norms.items()}
                    sample['models'][name] = dict(backend=backend, wall_ms=wall*1000,
                        speed=sample['seconds']/wall, load_s=calls[0]['model_load_s'],
                        rss=max(c['peak_rss_bytes'] for c in calls), scores=scores)
                    print(i, name, round(wall*1000, 2), 'ms', flush=True)
            report['samples'].append(sample)

    for name, info in report['models'].items():
        rows = [s['models'][name] for s in report['samples']]
        info.update(median_ms=median(r['wall_ms'] for r in rows), peak_rss_bytes=max(r['rss'] for r in rows),
                    median_load_s=median(r['load_s'] for r in rows), quality=metrics(rows, norms),
                    speed=sum(s['seconds'] for s in report['samples'])*1000/sum(r['wall_ms'] for r in rows))
    (out / 'report.json').write_text(json.dumps(report, indent=2, allow_nan=False)+'\n')


if __name__ == '__main__':
    main()
