"""Run pinned ai-sage E2E on public or paired private samples in the upstream reference environment."""
import argparse
import hashlib
import json
from pathlib import Path
import sys
import soundfile as sf
import torch

work = Path('.local/asr-quality/v4-probe')
source = work / 'transcribe.cpp-1690f28829bb5690de013b5b9b9d1c387b373209'
sys.path.insert(0, str(source / 'scripts'))
from lib.gigaam_v4_hf import load_model

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--dataset', type=Path)
parser.add_argument('--sha256')
args = parser.parse_args()
if args.dataset:
    snapshot = args.dataset.read_bytes()
    if hashlib.sha256(snapshot).hexdigest() != args.sha256:
        parser.error('Dataset digest mismatch')
    entries = json.loads(snapshot)['entries']
    folder = args.dataset.parent
else:
    entries = json.loads(Path(__file__).with_name('public.json').read_text())['entries']
    folder = source / 'samples'

torch.set_num_threads(4)
model, _ = load_model(work / 'checkpoint')
with torch.inference_mode():
    for entry in entries:
        name = entry['id']
        path = folder / entry['audio']
        if hashlib.sha256(path.read_bytes()).hexdigest() != entry['sha256']:
            raise ValueError('Audio digest mismatch')
        pcm, rate = sf.read(path, dtype='float32')
        if rate != 16000 or pcm.ndim != 1:
            raise ValueError('Expected 16 kHz mono')
        features, lengths = model.preprocessor(torch.from_numpy(pcm)[None], torch.tensor([len(pcm)]))
        encoded, lengths = model.encoder(features, lengths)
        text = model.decodings['e2e'].decode(model.heads['e2e'], encoded, lengths)[0][0]
        print(json.dumps({'sample_id': name, 'text': text}, ensure_ascii=False), flush=True)
