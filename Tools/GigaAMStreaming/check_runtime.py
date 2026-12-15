"""Probe the unmodified model and an isolated copy with only its capability bit changed."""
from pathlib import Path
import hashlib
import os
import subprocess
import tempfile

import gguf

frameworks = Path('Vendor/transcribe.spm/Artifacts/VoicePenGigaAM.xcframework/macos-arm64').resolve()
framework = frameworks / 'VoicePenGigaAM.framework'
model = Path('.local/asr-quality/v4-probe/v4-Q8_0.gguf')
with model.open('rb') as f:
    if hashlib.file_digest(f, 'sha256').hexdigest() != 'debd6179b9948beba5c60c0944285e577f732610dd50dee1233884e4b46e3e29':
        raise ValueError('Unexpected GGUF')
with tempfile.TemporaryDirectory() as tmp:
    exe = Path(tmp) / 'probe'
    subprocess.run(['clang', '-I', framework / 'Headers', '-F', frameworks, '-framework', 'VoicePenGigaAM',
                    '-Wl,-rpath,' + str(frameworks), Path(__file__).with_name('native.c'), '-o', exe], check=True)
    trace = Path(tmp) / 'unexpected.trace'
    env = dict(os.environ, VOICEPEN_CONTEXT_MS='invalid', VOICEPEN_TRACE=str(trace))
    subprocess.run([exe, model, '1'], env=env, check=True)
    if trace.exists():
        raise ValueError('App runtime wrote a diagnostic trace')
    variant = Path(tmp) / 'flag-only.gguf'
    variant.write_bytes(model.read_bytes())
    reader = gguf.GGUFReader(str(variant), mode='r+')
    field = reader.fields['stt.capability.streaming']
    if field.types != [gguf.GGUFValueType.BOOL] or field.contents():
        raise ValueError('Expected streaming=false')
    field.parts[field.data[0]][0] = True
    reader.data.flush()
    subprocess.run([exe, variant, '0'], check=True)
