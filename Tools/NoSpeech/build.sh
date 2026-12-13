#!/bin/bash
set -eu
d=.local/no-speech
mkdir -p "$d"
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcrun swiftc -O -emit-library -module-cache-path "$d/cache" VoicePen/Core/String+Trimming.swift VoicePen/Features/AudioProcessing/{AudioSilenceTrimmer,WhisperOptimalAudioProcessor}.swift VoicePen/Features/Transcription/TranscriptionPostFilter.swift Tools/NoSpeech/Signal.swift -o "$d/signal.dylib"
xcrun clang++ -dynamiclib -std=c++17 -O3 -F.build/debug -framework whisper -framework VoicePenGigaAM -Wl,-rpath,"$PWD/.build/debug" Tools/NoSpeech/native.cpp -o "$d/detectors.dylib"
