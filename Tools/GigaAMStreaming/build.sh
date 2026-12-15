#!/bin/sh
# Run from the repository root with the pinned v4 workspace.
set -eu
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
P=.local/asr-quality/v4-probe
T=Tools/GigaAMStreaming
D=.local/gigaam-stream-native
V=Vendor/transcribe-native
umask 077
mkdir -p "$D"
echo "debd6179b9948beba5c60c0944285e577f732610dd50dee1233884e4b46e3e29  $P/v4-Q8_0.gguf" | shasum -a 256 -c -
uv run --no-project --python 3.13 python "$V/tools/prepare.py" --archive "$P/source.tar.gz" --output "$D/src"
CXXFLAGS=-DVOICEPEN_STREAM_PROBE uv run --no-project --python 3.13 --with cmake==4.5.1 python "$V/tools/build.py" --cmake cmake --source "$D/src" --build "$D/build" --mode framework
F="$PWD/$D/build/src"
clang++ -std=c++17 -I"$D/src/include" -F"$F" -framework VoicePenGigaAM -Wl,-rpath,"$F" "$T/replay.cpp" -o "$D/replay"
clang -I"$D/src/include" -F"$F" -framework VoicePenGigaAM -Wl,-rpath,"$F" "$V/tests/v4.c" -o "$D/v4"
B="$PWD/Vendor/transcribe.spm/Artifacts/VoicePenGigaAM.xcframework/macos-arm64"
clang++ -std=c++17 -I"$B/VoicePenGigaAM.framework/Headers" -F"$B" -framework VoicePenGigaAM -Wl,-rpath,"$B" "$T/replay.cpp" -o "$D/bundled"
nm -gjU "$F/VoicePenGigaAM.framework/VoicePenGigaAM" > "$D/symbols"
grep -qx _transcribe_stream_begin "$D/symbols"
if grep -E '^_gg(ml|uf)_' "$D/symbols"; then exit 1; fi
