#!/bin/sh
set -eu
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
D=$(cd "$1" && pwd)
shift
B="$PWD/.build/debug"
C=.build/checkouts
ditto "$B/VoicePenCore_VoicePenCore.bundle" "$D/VoicePenCore_VoicePenCore.bundle"
compile_smoke() {
    xcrun swiftc -parse-as-library -target arm64-apple-macos15.0 -I "$B" -F "$B" -L "$B" -lVoicePenCore -framework whisper \
    -I "$C/STTextView/Sources/STObjCLandShim/include" \
    -I "$C/FluidAudio/Sources/FastClusterWrapper/include" -I "$C/FluidAudio/Sources/MachTaskSelfWrapper/include" \
    -Xcc -fmodule-map-file=.build/out/Intermediates.noindex/GeneratedModuleMaps/CRNNoise.modulemap \
    -Xcc -fmodule-map-file=.build/out/Intermediates.noindex/GeneratedModuleMaps/CTOML.modulemap \
    -Xlinker -rpath -Xlinker "$D/VoicePen.app/Contents/Frameworks" -Xlinker -rpath -Xlinker "$B" \
    "$@" -o "$D/$binary"
}
if [ "${1:-}" = "--meeting-levels" ]; then
    binary=meeting-level-probe
    compile_smoke Tools/GigaAMStreaming/MeetingLevelProbe.swift
    shift
else
    binary=client-smoke
    compile_smoke Tools/GigaAMStreaming/ClientSmoke.swift Tools/GigaAMStreaming/PipelineSmoke.swift
fi
"$D/$binary" "$@"
