# VoicePen whisper.cpp package wrapper

This local package exposes the official prebuilt
[`whisper.cpp`](https://github.com/ggml-org/whisper.cpp) XCFramework to VoicePen.
The release URL and SwiftPM checksum are pinned in `Package.swift`.

Current runtime: **1.9.6-dev**, distributed as official binary release
[`b5907`](https://github.com/ggml-org/whisper.cpp/releases/tag/b5907), linked from
[the v1.9.6 release](https://github.com/ggml-org/whisper.cpp/releases/tag/v1.9.6).
The v1.9.6 release itself has no binary assets.

The binary tag resolves to source commit
`5eaee0cc9024eb9e9a99469199920c8b7f5cb9ec`. The stable v1.9.6 tag is
`96ec4d9823e9d0211944172da35f9f29134af990`, one subsequent commit changing
only the CMake math-library condition. The tags have the same runtime sources.

The b5907 XCFramework SHA-256, verified against the GitHub asset digest and
downloaded archive, is
`2482ad38f3c8f25a0521d284c9ad3e5838aaa812f57c936f32624b9b7b1bc36c`.
The binary's `whisper_version()` reports `1.9.6-dev`; execution diagnostics
retain that native version string.

The legacy source tree remains in this directory for repository history, but it
is not compiled by the current package manifest.
