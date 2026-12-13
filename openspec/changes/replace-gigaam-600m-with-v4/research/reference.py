"""Run pinned ai-sage E2E on the public samples in the upstream reference environment."""
import json
from pathlib import Path
import sys
import soundfile as sf
import torch

work = Path('.local/asr-quality/v4-probe')
source = work / 'transcribe.cpp-1690f28829bb5690de013b5b9b9d1c387b373209'
sys.path.insert(0, str(source / 'scripts'))
from lib.gigaam_v4_hf import load_model

torch.set_num_threads(4)
model, _ = load_model(work / 'checkpoint')
with torch.inference_mode():
    for name in ['ru', 'ru-short', 'ru-long', 'jfk', 'dots']:
        pcm, rate = sf.read(source / 'samples' / (name + '.wav'), dtype='float32')
        assert rate == 16000 and pcm.ndim == 1
        features, lengths = model.preprocessor(torch.from_numpy(pcm)[None], torch.tensor([len(pcm)]))
        encoded, lengths = model.encoder(features, lengths)
        text = model.decodings['e2e'].decode(model.heads['e2e'], encoded, lengths)[0][0]
        print(json.dumps({'sample_id': name, 'text': text}, ensure_ascii=False), flush=True)
