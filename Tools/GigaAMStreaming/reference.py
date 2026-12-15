"""Export private, paired stream controls in the ignored experiment directory."""
import json
from pathlib import Path
import numpy as np
import soundfile as sf
import torch
import probe

ROOT = Path('.local/gigaam-stream-native')


def inputs():
    for item in json.loads((probe.RESEARCH / 'public.json').read_text())['entries']:
        path = probe.SRC / 'samples' / item['audio']
        probe.verify(path, item['sha256'])
        yield item['id'], path
    index = Path('.local/lid/sample.json')
    if index.exists():
        items = json.loads(index.read_text())
        for lang, mixed in [('ru', False), ('ru', True), ('en', False)]:
            candidates = [Path(i['path']) for i in items if i['label'] == lang and i['mixed'] == mixed]
            matches = [p for p in candidates if p.is_file() and sf.info(p).samplerate == 16000 and 2 < sf.info(p).duration < 6]
            for i, path in enumerate(matches[:2]):
                yield f'local-{"mixed" if mixed else lang}-{i}', path


@torch.inference_mode()
def main():
    for line in (probe.RESEARCH / 'inputs.sha256').read_text().splitlines():
        sha, file = line.split()
        if file.startswith('checkpoint/') and not file.endswith('.safetensors'):
            probe.verify(probe.WORK / file, sha)
    probe.verify(probe.WORK / 'v4-Q8_0.gguf', 'debd6179b9948beba5c60c0944285e577f732610dd50dee1233884e4b46e3e29')
    torch.set_num_threads(1)
    modeling = probe.import_modeling(probe.CHECKPOINT)
    model = probe.gguf_model(modeling, probe.WORK / 'v4-Q8_0.gguf')
    files = list(inputs())
    long, rate = sf.read(probe.SRC / 'samples/dots-full.wav', dtype='float32')
    assert rate == 16000 and long.ndim == 1 and np.isfinite(long).all()
    long.tofile(ROOT / 'long.raw')
    for context in (320, 160, 640):
        for label, path in files:
            pcm, rate = sf.read(path, dtype='float32')
            assert rate == 16000 and pcm.ndim == 1 and np.isfinite(pcm).all()
            pcm.tofile(ROOT / (label+'.pcm'))
            stream = modeling.GigaAMStreaming(model, context)
            trace = []
            def record(x):
                trace.append(x.float().contiguous().numpy().reshape(-1).copy())
            original = model.encoder._stream_layer
            def layer(*args, **kwargs):
                x = original(*args, **kwargs)
                record(x)
                return x
            hooks = []
            if label == 'ru' and context == 320:
                model.encoder._stream_layer = layer
                def frontend(_, args, out):
                    record(args[0].transpose(1, 2))
                    record(out[0])
                hooks.append(model.encoder.frontend.register_forward_hook(frontend))
                hooks.append(model.encoder.encoder.out_norm.register_forward_hook(lambda m, a, out: record(out)))
            text = ''.join(stream.transcribe_partial(x)['e2e'].text for x in torch.from_numpy(pcm).split(1600))
            text += stream.flush()['e2e'].text
            if hooks:
                for hook in hooks:
                    hook.remove()
                model.encoder._stream_layer = original
                np.concatenate(trace).tofile(ROOT / 'reference.f32')
            s = stream.decoder_states['e2e']
            row = dict(text=text, tokens=list(map(int,s.tokens)), frames=list(map(int,s.frames)),
                       length=int(stream.encoder_state.position))
            (ROOT / f'{label}-{context}.json').write_text(json.dumps(row))
            print(context, label, row['length'], flush=True)


if __name__ == '__main__':
    main()
