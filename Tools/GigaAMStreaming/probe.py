"""Offline investigation only. Run from the repository root with the pinned v4 reference environment."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import sys
import time

import gguf
import numpy as np
from omegaconf import OmegaConf
import sentencepiece as spm
import soundfile as sf
import torch

WORK = Path('.local/asr-quality/v4-probe')
SRC = WORK / 'transcribe.cpp-1690f28829bb5690de013b5b9b9d1c387b373209'
CHECKPOINT = WORK / 'checkpoint'
RESEARCH = Path('openspec/changes/archive/2026-12-13-replace-gigaam-600m-with-v4/research')
sys.path.insert(0, str(SRC / 'scripts'))
from lib.gigaam_v4_hf import import_modeling, load_model


def verify(path, digest):
    with path.open('rb') as f:
        if hashlib.file_digest(f, 'sha256').hexdigest() != digest:
            raise ValueError(f'Unexpected file: {path.name}')


def tensor_name(key):
    # Inverse of the pinned scripts/convert-gigaam-v4.py naming scheme.
    key = re.sub(r'^encoder.encoder_embed.conv([123])\.', lambda m: f'enc.frontend.conv.{int(m[1])-1}.', key)
    key = re.sub(r'^heads.e2e.decoder.lstm.weight_(ih|hh)_l(\d+)$',
                 lambda m: 'pred.lstm.' + m[2] + ('.Wx' if m[1] == 'ih' else '.Wh'), key)
    for old, new in [
        ('encoder.encoder_embed.', 'enc.frontend.'), ('encoder.encoder.encoders.', 'enc.stages.'),
        ('convnext.depthwise_conv.', 'convnext.conv.dw.'), ('convnext.pointwise_conv1.', 'convnext.conv.pw1.'),
        ('convnext.pointwise_conv2.', 'convnext.conv.pw2.'), ('feed_forward1.', 'ff1.'),
        ('feed_forward2.', 'ff2.'), ('self_attn.', 'attn.'), ('conv_module.in_proj.', 'conv_in.'),
        ('conv_module.out_proj.', 'conv_out.'), ('conv_module.depthwise_conv.', 'conv.dw.'),
        ('conv_module.weighted_mean.weights', 'conv.weighted_mean.weight'), ('.norm.weight', '.out_norm.weight'),
        ('in_proj.', 'in.'), ('out_proj.', 'out.'), ('heads.e2e.decoder.embed.', 'pred.embed.'),
        ('heads.e2e.joint.joint_net.1.', 'joint.out.'), ('heads.e2e.joint.', 'joint.'),
        ('preprocessor.featurizer.0.spectrogram.window', 'frontend.window'),
        ('preprocessor.featurizer.0.mel_scale.fb', 'frontend.mel_filterbank')
    ]:
        key = key.replace(old, new)
    return key


def gguf_model(modeling, path):
    # Build empty reference topology. No safetensors are read on this path.
    cfg = OmegaConf.create(json.loads((CHECKPOINT / 'config.json').read_text())['cfg'])
    for decoding in cfg.decodings.values():
        decoding.model_path = str(CHECKPOINT / Path(decoding.model_path).name)
    model = modeling.GigaAMDualASR(cfg).float().eval()
    del model.heads['raw']
    reader = gguf.GGUFReader(str(path))
    sp = spm.SentencePieceProcessor(model_file=str(CHECKPOINT / 'e2e_tokenizer.model'))
    pieces = [sp.id_to_piece(i) for i in range(len(sp))] + ['<blank>']
    if reader.fields['tokenizer.ggml.tokens'].contents() != pieces or reader.fields['tokenizer.ggml.blank_token_id'].contents() != len(sp):
        raise ValueError('Tokenizer mismatch')
    tensors = {t.name: t for t in reader.tensors}

    def take(name):
        tensor = tensors.pop(name)
        return torch.from_numpy(gguf.dequantize(tensor.data, tensor.tensor_type).copy())

    def meta(name):
        return torch.as_tensor(reader.fields['stt.gigaam.encoder.' + name].contents())

    state = model.state_dict()
    for key, target in state.items():
        name = tensor_name(key)
        if 'rope_bank' in key:
            # Generated positional tables, as in the native loader.
            continue
        if key.endswith('.input_scale'):
            val = meta('stage_input_scales')[int(key.split('.')[3])]
        elif key.endswith('.residual_scales'):
            val = meta('stage_' + key.split('.')[3] + '.residual_scales')
        elif key.startswith('encoder.encoder.out_norm.'):
            val = meta(key.removeprefix('encoder.encoder.'))
        elif key.endswith('bias_hh_l0'):
            val = torch.zeros_like(target)
        elif key.endswith('bias_ih_l0'):
            val = take('pred.lstm.0.bias')
        else:
            val = take(name)
            if name == 'frontend.mel_filterbank':
                val = val.T
        if val.numel() != target.numel():
            raise ValueError(key)
        target.copy_(val.reshape_as(target))

    for index, stack in enumerate(model.encoder.encoder.encoders):
        # The converter folds weight_scale into both matrices and quantizes
        # them separately. Use the actual reverse tensor for the return path.
        reverse = take(f'enc.stages.{index}.proj_out.weight')
        stack.proj.forward = lambda x, transpose=False, f=stack.proj.weight, r=reverse: torch.nn.functional.linear(x, r if transpose else f)
    if tensors:
        raise ValueError(f'Unused GGUF tensors: {list(tensors)}')
    return model


@torch.inference_mode()
def measure(model, modeling, wave, context, packet):
    stream = modeling.GigaAMStreaming(model, context)
    chunks = []
    first = None
    samples = 0
    start = time.perf_counter()
    for part in wave.split(packet):
        delta = stream.transcribe_partial(part)['e2e'].text
        samples += part.numel()
        if delta:
            chunks.append(delta)
            if first is None:
                first = samples / 16000
    before = time.perf_counter()
    tail = stream.flush()['e2e'].text
    end = time.perf_counter()
    if stream.flush()['e2e'].text:
        raise RuntimeError('Second flush emitted duplicate text')
    buffers = (*stream.encoder_state.tensors(), *stream.encoder_state.frontend)
    state_bytes = sum(x.numel() * x.element_size() for x in buffers if x is not None)
    return ''.join(chunks) + tail, dict(first_s=first, updates=len(chunks), state_bytes=state_bytes,
        feed_ms=round((before-start)*1000, 1), flush_ms=round((end-before)*1000, 1))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--gguf', type=Path, default=WORK / 'v4-Q8_0.gguf')
    parser.add_argument('--compare', action='store_true')
    parser.add_argument('--local-index', type=Path, help='Use two short clips per group from the local TinyLID index instead of public WAVs')
    parser.add_argument('--threads', type=int, default=4)
    args = parser.parse_args()
    for line in (RESEARCH / 'inputs.sha256').read_text().splitlines():
        sha, file = line.split()
        if file.startswith('checkpoint/') and (args.compare or not file.endswith('.safetensors')):
            verify(WORK / file, sha)
    verify(args.gguf, 'debd6179b9948beba5c60c0944285e577f732610dd50dee1233884e4b46e3e29')
    torch.set_num_threads(args.threads)
    torch.manual_seed(0)
    modeling = import_modeling(CHECKPOINT)
    quant = gguf_model(modeling, args.gguf)
    ref = None
    if args.compare:
        ref, _ = load_model(CHECKPOINT)
        del ref.heads['raw']
    files = []
    if args.local_index:
        items = json.loads(args.local_index.read_text())
        for lang, mixed in [('ru', False), ('ru', True), ('en', False)]:
            candidates = [Path(i['path']) for i in items if i['label'] == lang and i['mixed'] == mixed]
            matches = [p for p in candidates if p.is_file() and sf.info(p).samplerate == 16000 and 2 < sf.info(p).duration < 6]
            if len(matches) < 2:
                raise ValueError('Need two 2–6 second clips per group')
            for i, path in enumerate(matches[:2]):
                files.append((f'local-{"mixed" if mixed else lang}-{i}', path))
    else:
        for entry in json.loads((RESEARCH / 'public.json').read_text())['entries']:
            path = SRC / 'samples' / entry['audio']
            verify(path, entry['sha256'])
            files.append((entry['id'], path))
    for label, path in files:
        audio, rate = sf.read(path, dtype='float32')
        if rate != 16000 or audio.ndim != 1 or not np.isfinite(audio).all():
            raise ValueError('Expected finite 16 kHz mono')
        wave = torch.from_numpy(audio)
        with torch.inference_mode():
            features, lengths = quant.preprocessor(wave[None], torch.tensor([len(wave)]))
            encoded, lengths = quant.encoder(features, lengths)
            offline = quant.decodings['e2e'].decode(quant.heads['e2e'], encoded, lengths)[0][0]
        for context in (160, 320, 640):
            text, row = measure(quant, modeling, wave, context, 1600)
            row['offline_match'] = text == offline
            row['offline_words_match'] = re.findall(r'\w+', text.casefold()) == re.findall(r'\w+', offline.casefold())
            if not text.strip():
                raise RuntimeError(f'Empty output: {label}')
            if ref is not None:
                expected, _ = measure(ref, modeling, wave, context, 1600)
                row['reference_match'] = text == expected
            replay, _ = measure(quant, modeling, wave, context, 997)
            row['packet_match'] = replay == text
            print(json.dumps(dict(sample=label, duration=len(audio)/16000, context=context, **row)), flush=True)


if __name__ == '__main__':
    main()
