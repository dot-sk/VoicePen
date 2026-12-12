# Verification

- Downloaded the official b5907 XCFramework and verified SHA-256 `2482ad38f3c8f25a0521d284c9ad3e5838aaa812f57c936f32624b9b7b1bc36c` against its GitHub asset digest.
- Compared b5907 to v1.9.6 through GitHub's compare API. Only `ggml/src/CMakeLists.txt` differs, in the math-library condition.
- Loaded the macOS binary and verified `whisper_version()` returns `1.9.6-dev`.
- `openspec validate update-whisper-runtime --strict --no-interactive` passed.
- `make test TEST_JOBS=3 OPENSPEC=/private/tmp/vp-metrics/node_modules/.bin/openspec` passed. The override uses the repository's pinned OpenSpec 1.8.0 for main-spec validation.
- `make build DERIVED_DATA=/private/tmp/vp-dd-whisper XCODEBUILD_JOBS=3` passed.

Native inference, Q5/Q8 regression fixtures, coexistence, and comparative performance are evaluated separately before publication. Environment-gated native tests are skipped by the default unit command.
