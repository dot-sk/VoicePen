"""Isolate timing changes by passing Metal frames to the PyTorch joint."""
import json
import os
import subprocess
import numpy as np
import torch
import probe
from compare import ROOT, rows


@torch.inference_mode()
def main():
    torch.set_num_threads(1)
    modeling = probe.import_modeling(probe.CHECKPOINT)
    weights = probe.WORK / 'v4-Q8_0.gguf'
    model = probe.gguf_model(modeling, weights)
    head = model.heads['e2e']
    for label in ('dots', 'ru-short'):
        ref = json.loads((ROOT / f'{label}-160.json').read_text())
        trace = ROOT / f'{label}.trace'
        output = ROOT / f'{label}.diagnostic'
        trace.write_bytes(b'')
        with output.open('wb') as out, output.with_suffix('.diagnostic.log').open('wb') as log:
            subprocess.run([ROOT/'replay', weights, ROOT/f'{label}.pcm', '1600'], check=True,
                           env=dict(os.environ, VOICEPEN_TRACE=str(trace), VOICEPEN_CONTEXT_MS='160'),
                           stdout=out, stderr=log)
        native, = rows(output)
        assert native['tokens'] == ref['tokens']
        blocks = np.fromfile(trace, dtype=np.float32).reshape(-1, 54272)
        metal = torch.from_numpy(blocks[:, -3072:].reshape(-1, 768)[:ref['length']].copy())
        state = modeling.DecoderStreamState()
        for part in metal.split(4):
            modeling.decode_frames(head, model.decodings['e2e'], part.T[None], state)
        print(label, 'PyTorch on Metal frames matches native', state.frames == native['frames'])
        stream = modeling.GigaAMStreaming(model, 160)
        frames = []
        hook = model.encoder.encoder.out_norm.register_forward_hook(lambda m, args, x: frames.append(x[0]))
        for part in torch.from_numpy(np.fromfile(ROOT/f'{label}.pcm', dtype=np.float32)).split(1600):
            stream.transcribe_partial(part)
        stream.flush()
        hook.remove()
        cpu = torch.cat(frames)
        predicted, hidden = head.decoder.predict(None, None)
        for token, a, b in zip(ref['tokens'], ref['frames'], native['frames']):
            if a != b:
                scores = head.joint.joint(torch.stack([cpu[a],metal[a]])[:,None], predicted.expand(2,-1,-1))
                margins = scores[:,0,0,token] - scores[:,0,0,head.decoder.blank_id]
                print(label,a,b,'token minus blank, CPU and Metal',margins.tolist())
            predicted, hidden = head.decoder.predict(torch.tensor([[token]]),hidden)


if __name__ == '__main__':
    main()
