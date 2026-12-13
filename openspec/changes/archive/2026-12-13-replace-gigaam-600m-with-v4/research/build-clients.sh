set -eu
P=.local/asr-quality/v4-probe
S=$P/transcribe.cpp-1690f28829bb5690de013b5b9b9d1c387b373209
B=$S/build
F=$P/baseline-artifacts/VoicePenGigaAM.xcframework/macos-arm64/VoicePenGigaAM.framework
C=Vendor/transcribe-native/tests/client.c
test -f "$F/Versions/A/VoicePenGigaAM" || { echo "Missing archived baseline framework: $F" >&2; exit 1; }
clang -std=c11 -O2 -I "$F/Headers" "$C" "$F/Versions/A/VoicePenGigaAM" -Wl,-rpath,"$PWD/$(dirname "$F")" -o "$P/old-client"
clang -std=c11 -O2 -I "$S/include" -c "$C" -o "$P/v4-client.o"
clang++ "$P/v4-client.o" "$B/src/libtranscribe.a" "$B/ggml/src/libggml.a" "$B/ggml/src/libggml-cpu.a" "$B/ggml/src/ggml-metal/libggml-metal.a" "$B/ggml/src/libggml-base.a" -framework Accelerate -framework Foundation -framework Metal -framework MetalKit -o "$P/v4-client"
