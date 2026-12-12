# Verification

- FluidAudio is pinned at tag `v0.18.7`, commit `a4a2679591e9c9c2fa73c417f60c5cdc1930bdfb`, in both SwiftPM and Xcode lockfiles. Other dependency versions remain unchanged.
- The tagged Swift 6.2 manifest requires the explicit `Diarizer` trait. TTS and Rust normalization remain disabled. The application link file list contains neither NemoTextProcessing nor LuxTtsG2pResources.
- Official tagged sources retain local `Nemotron3Models.load` and `StreamingNemotronAsrManager.loadModels(from:)`. The latter accepts the existing encoder, computes log-mel features natively and probes the encoder at load. VoicePen continues using local loading with its existing immutable manifests and compute policy.
- `openspec validate upgrade-fluidaudio-runtime --strict --no-interactive` passed using the project-pinned OpenSpec 1.8.0 CLI at `/private/tmp/vp-metrics/node_modules/.bin/openspec`.
- `make test TEST_JOBS=3 OPENSPEC=/private/tmp/vp-metrics/node_modules/.bin/openspec` passed all 21 main specs and 784 tests in 87 suites on the second full run. Tests completed in 24.908 seconds. The first run under concurrent build load had one existing timeout-test failure in `hungMeetingProcessingTimesOutAndLeavesProcessingState`. That test passed in isolation and in the second full run.
- `make build DERIVED_DATA=/private/tmp/vp-dd-fluid XCODEBUILD_JOBS=3` passed.
- `xcrun swift format lint --strict VoicePen/Features/Transcription/NemotronModelDownloadClient.swift VoicePenTests/Transcription/NemotronTranscriptionTests.swift` and `git diff --check` passed.

## Native checks

Verified with strict OpenSpec validation, 784 unit tests on retry, Debug build and three enabled Nemotron native tests including silence, short words, chunk boundaries, cancellation and reuse. One existing meeting timeout test failed under load, then passed in isolation and on the full rerun.

After warm-up, median of three JFK runs (11 s) was 2.294 → 2.284 s, RTF 0.2085 → 0.2077. Both returned 0% normalized WER. Peak process RSS was 2964 → 2941 MiB. Preparation with warm system caches took 23.92 → 23.83 s. The first upgraded run during compilation measured 3.137 s and was repeated without competing builds.

On a 29.1 s two-voice clip, both versions produced identical seven turns, including speaker IDs and boundaries. Median time was 305 → 301 ms, peak RSS 115 → 108 MiB. These are small regression fixtures, not a corpus accuracy benchmark.

Diarization preparation was 240 → 204 ms and RTF was 0.0105 → 0.0103. The first system compilation of the previous English encoder took 424 s and was excluded from warm measurements. Existing caches that still reference 0.17.7 can be refreshed with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift package resolve --force-resolved-versions` before running tests.
