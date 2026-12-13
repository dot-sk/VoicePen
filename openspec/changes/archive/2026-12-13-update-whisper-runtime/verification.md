# Verification

- Downloaded the official b5907 XCFramework and verified SHA-256 `2482ad38f3c8f25a0521d284c9ad3e5838aaa812f57c936f32624b9b7b1bc36c` against its GitHub asset digest.
- Compared b5907 to v1.9.6 through GitHub's compare API. Only `ggml/src/CMakeLists.txt` differs, in the math-library condition.
- Loaded the macOS binary and verified `whisper_version()` returns `1.9.6-dev`.
- `openspec validate update-whisper-runtime --strict --no-interactive` passed.
- `make test TEST_JOBS=3 OPENSPEC=/private/tmp/vp-metrics/node_modules/.bin/openspec` passed. The override uses the repository's pinned OpenSpec 1.8.0 for main-spec validation.
- `make build DERIVED_DATA=/private/tmp/vp-dd-whisper XCODEBUILD_JOBS=3` passed.

Verified with strict OpenSpec validation, 782 tests, a Debug app build and native Q5/Q8 Metal tests covering legacy model companions, timestamps and confidence. The GigaAM coexistence runner passed in both load orders, including cancellation and reuse.

On Q8, after one warm-up, median of three runs on synthetic Russian (7.50 s) went from 452 to 470 ms and on JFK (11 s) from 444 to 455 ms. Both clips retained 0% normalized word error. Peak test-process RSS was 1071 → 1139 MiB and 1122 → 1130 MiB respectively. The small samples and cache effects limit performance conclusions.

The corresponding real-time factors were 0.0603 → 0.0626 and 0.0403 → 0.0413. Load plus preparation took 1.42 → 7.45 seconds on the first clip and 0.84 → 0.85 seconds on the second. The first run of the previous binary also took 6.97 seconds on an uncached launch. These timings include warm-up and system cache effects.
