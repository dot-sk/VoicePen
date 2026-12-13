#!/bin/sh
set -eu
research=$(cd "$(dirname "$0")" && pwd)
work=.local/asr-quality/v4-probe
commit=1690f28829bb5690de013b5b9b9d1c387b373209
revision=180301a192bb45bc2b2ca122e0d4aab24ffe7a96
mkdir -p .local/asr-quality
mkdir "$work"
(
    cd "$work"
    mkdir checkpoint
    curl -fsSL --retry 2 "https://codeload.github.com/handy-computer/transcribe.cpp/tar.gz/$commit" -o source.tar.gz
    for f in config.json raw_tokenizer.model e2e_tokenizer.model modeling_gigaam.py model.safetensors; do
        curl -fsSL --retry 2 "https://huggingface.co/ai-sage/GigaAM-v4/resolve/$revision/$f" -o "checkpoint/$f"
    done
    shasum -a 256 -c "$research/inputs.sha256"
    tar -xzf source.tar.gz
    cd "transcribe.cpp-$commit"
    uv --native-tls run --no-project --python 3.13 --with cmake==4.5.1 cmake -B build \
        -DTRANSCRIBE_BUILD_TOOLS=ON -DTRANSCRIBE_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DCMAKE_BUILD_TYPE=Release
    uv --native-tls run --no-project --python 3.13 --with cmake==4.5.1 cmake --build build --target transcribe-quantize transcribe -j2
    uv --native-tls run --no-project --python 3.13 --with numpy==2.5.5 --with gguf==0.19.0 \
        --with sentencepiece==0.2.3 --with safetensors==0.8.0 python scripts/convert-gigaam-v4.py ../checkpoint ../v4-F32.gguf
    for q in F16 Q8_0; do
        build/bin/transcribe-quantize ../v4-F32.gguf "../v4-$q.gguf" --quant "$q"
    done
)
if [ -n "${BASELINE_ARTIFACTS:-}" ]; then
    cp -R "$BASELINE_ARTIFACTS" "$work/baseline-artifacts"
    sh "$research/build-clients.sh"
fi
