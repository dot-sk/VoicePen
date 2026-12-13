#!/bin/bash
set -eu
d="$PWD/.build/debug"
env DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swiftc -parse-as-library -O -target arm64-apple-macos15.0 -module-cache-path .local/lid/cache -I "$d" -F "$d" -Xlinker -rpath -Xlinker "$d" Tools/TinyLID/Switch.swift -lc++ -framework VoicePenGigaAM -o .local/lid/switch
