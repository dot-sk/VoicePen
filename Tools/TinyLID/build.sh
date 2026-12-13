#!/bin/bash
set -eu
mkdir -p .local/lid
rustc --edition 2024 --crate-type cdylib --cfg 'feature="std"' --cfg 'feature="c-api"' -C opt-level=3 -C codegen-units=1 -C panic=abort "$1/src/lib.rs" -o .local/lid/liblid.dylib
src=Vendor/rnnoise.spm/Sources/CRNNoise
clang -dynamiclib -O3 -DDISABLE_DEBUG_FLOAT -DRNNOISE_BUILD -DUSE_WEIGHTS_FILE -I"$src" -I"$src/include" -I"$src/x86" -I/opt/homebrew/include -L/opt/homebrew/lib -lsoxr Tools/TinyLID/denoise.c "$src"/*.c -o .local/lid/rn.dylib
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -O -emit-library -module-cache-path .local/lid/cache VoicePen/Features/AudioProcessing/AudioSilenceTrimmer.swift Tools/TinyLID/Trim.swift -o .local/lid/trim.dylib
clang -O3 -I"$1/include" Tools/TinyLID/probe.c .local/lid/liblid.dylib -lz -o .local/lid/probe
