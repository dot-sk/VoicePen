"""Summarize paired private evidence without printing any transcripts."""
import argparse
import json
from pathlib import Path
from statistics import median

import perftest as bench


def read_rows(path):
    return [json.loads(line) for line in path.read_text().splitlines()]


def compare(dataset, digest, native, official):
    pins = json.loads((bench.ROOT / 'Vendor/transcribe-native/pins.json').read_text())
    entries = bench.verified_entries(dataset, digest, pins['evaluation_inputs']['corpus_recordings'])
    report = json.loads((native / 'report.json').read_text())
    if report['dataset_sha256'] != digest or report['revision'] != bench.REVISION:
        raise ValueError('Unexpected dataset or runtime')
    if {k: v['sha256'] for k, v in report['models'].items()} != bench.DIGESTS:
        raise ValueError('Unexpected model identity')
    oracle = read_rows(official)
    ids = [e['id'] for e in entries]
    if [r['sample_id'] for r in oracle] != ids or [s['id'] for s in report['samples']] != ids:
        raise ValueError('Incomplete or reordered corpus')
    calls = {}
    for call in read_rows(native / 'runs.jsonl'):
        calls.setdefault((call['sample_id'], call['model']), []).append(call)
    norms = bench.frozen_norms(pins)
    texts = {'official': [o['text'] for o in oracle]}
    if any(not text.strip() for text in texts['official']):
        raise ValueError('Empty reference inference')
    output = {'scope': 'frozen' if digest == pins['evaluation_inputs']['dataset_sha256'] else 'diagnostic',
              'seconds': sum(e['duration'] for e in entries), 'recordings': len(entries)}
    for model in bench.DIGESTS:
        rows = []
        texts[model] = []
        for entry, sample in zip(entries, report['samples']):
            if entry['sha256'] != sample['sha256'] or set(sample['models']) != set(bench.DIGESTS):
                raise ValueError('Unpaired audio or model')
            backend = sample['models'][model]['backend']
            group = calls.pop((entry['id'], model), [])
            _, validated = bench.validate_calls(backend, group, round(entry['duration'] * 16000))
            texts[model].append(validated[0]['text'])
            rows.append(validated)
        walls = [median(c['native_wall_s'] for c in row) for row in rows]
        output[model] = dict(speed=output['seconds']/sum(walls), median_ms=median(walls)*1000,
                             peak_mib=max(c['peak_rss_bytes'] for row in rows for c in row)/2**20,
                             load_ms=median(row[0]['model_load_s'] for row in rows)*1000,
                             stages_ms={k: median(median(c[k] for c in row) for row in rows)
                                        for k in ('mel_ms', 'encode_ms', 'decode_ms')})
    if calls:
        raise ValueError('Unexpected calls')
    for model, hypotheses in texts.items():
        rows = [dict(scores={k: bench.evaluate.edit_metrics(e['reference'], h, norm)
                             for k, norm in norms.items()}) for e,h in zip(entries, hypotheses)]
        result = output.setdefault(model, {})
        result['quality'] = bench.metrics(rows, norms)
        result['capitalized'] = sum(t.lstrip()[:1].isupper() for t in hypotheses)
        result['terminal'] = sum(t.rstrip().endswith(('.', '?', '!', '…')) for t in hypotheses)
        for ref in ('official', 'F16'):
            pairs = list(zip(texts[ref], hypotheses))
            result[ref] = dict(exact=sum(a == b for a,b in pairs),
                               normalized=sum(norms['base'](a) == norms['base'](b) for a,b in pairs))
    return output


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('dataset', type=Path)
    parser.add_argument('digest')
    parser.add_argument('native', type=Path)
    parser.add_argument('official', type=Path)
    print(json.dumps(compare(**vars(parser.parse_args())), indent=2, allow_nan=False))
