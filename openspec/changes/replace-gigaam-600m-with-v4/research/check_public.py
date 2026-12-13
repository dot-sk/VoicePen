"""Compare the packaged Swift output to native Q8, F16 and official E2E."""
import json
from pathlib import Path
import re
from statistics import median

work = Path('.local/asr-quality/v4-probe')
entries = json.loads(Path(__file__).with_name('public.json').read_text())['entries']
adapter = json.loads((work / 'adapter.json').read_text())
package = json.loads((work / 'package/manifest.json').read_text())
model_hash = package['model']['gguf_sha256']
binary = 'VoicePenGigaAM.framework/Versions/A/VoicePenGigaAM'
if adapter['model_sha256'] != model_hash or adapter['runtime_sha256'] != package['files'][binary]:
    raise ValueError('Wrong model or runtime')
if adapter['snapshot_id'] != 'transcribe-1690f288' or adapter['preprocessing_passes'] != 0:
    raise ValueError('Unexpected public inputs')
reference = [json.loads(line) for line in (work / 'reference.jsonl').read_text().splitlines()]
calls = [json.loads(line) for line in (work / 'public-1/runs.jsonl').read_text().splitlines()]
rows = adapter['recordings']
ids = [e['id'] for e in entries]
if [r['sample_id'] for r in reference] != ids or [r['sample_id'] for r in rows] != ids:
    raise ValueError('Unexpected sample order or membership')
for entry, row, official in zip(entries, rows, reference):
    if row['sample_count'] != round(entry['duration'] * 16000) or not row['native_backend'].startswith('MTL'):
        raise ValueError('Unexpected sample count or backend')
    text = row['text']
    for name in ['F16', 'Q8_0']:
        samples = [c for c in calls if c['sample_id'] == entry['id'] and c['model'] == name]
        if [c['repeat'] for c in samples] != [0, 1, 2] or any(c['text'] != text for c in samples):
            raise ValueError(f"{entry['id']} differs from {name}")
    if not text.strip() or re.findall(r'\w+', text) != re.findall(r'\w+', official['text']):
        raise ValueError(f"{entry['id']} words differ from official E2E")
    print(entry['id'], 'exact' if text == official['text'] else 'formatting differs', round(row['adapter_wall_s'] * 1000, 2), 'ms')
print('Median adapter minus native stages (ms)', round(median(r['adapter_wall_s'] - r['native_compute_s'] for r in rows)*1000, 2))
