## 1. Lock contracts and compare candidates

- [x] 1.1 Add automated native parity and failure fixtures for verified package load, unsupported options, Metal failure, malformed input, silence, cancellation/reuse, speech across windows and final partial buffers.
- [x] 1.2 Cover report rejection for wrong model, missing or duplicate calls, non-Metal execution, incomplete corpus, changed audio and unstable transcripts. Compare official v4, F16 and Q8_0 and record paired 600M latency, memory, four WER/CER protocols and formatting on the 27-recording archive diagnostic. Keep human-reference acceptance separate.
- [x] 1.3 Add Swift tests for v4 selection, restart, legacy active and remembered IDs, confirmed installation, cleanup after verification, interrupted downloads and cleanup, unrelated files, symlinks, active use, history and unaffected selections.
- [x] 1.4 Exercise existing standard/maximum decoding, captured profile, VAD retry and Whisper restoration tests. Extend capability and diagnostic tests for automatic RU/EN, disabled options, package mismatch and missing Metal.
- [x] 1.5 Test multi-piece confidence, repeated words, punctuation, missing scores and persisted policy isolation. Exercise dictionary, Meeting timing, speaker labels, retries, load sharing and both framework load orders.

## 2. Replace the profile

- [x] 2.1 Record the native profile decision, pin source and conversion toolchain, verify provenance and licenses, select one precision from 1.2 and package the isolated runtime with reproducible checksums.
- [x] 2.2 Replace CTC-specific adapter, timing, review evidence and diagnostics with tested RNN-T behavior. Verify packaged Swift output against native calls and measure adapter overhead.
- [x] 2.3 Replace the manifest and settings routes, implement migration and safe obsolete file cleanup. Align language routing with concurrent changes.
- [x] 2.4 Remove 600M production paths, patches, build and publication recipes and obsolete tests. Retain shared benchmark helpers or relocate them with the evidence before removal. Update documentation and verify a clean build requires only v4 assets.

## 3. Verify integration

- [x] 3.1 Run strict OpenSpec validation, make test, make build and make integration-test. Verify local app-host execution and long input stress coverage.
- [x] 3.2 Verify separate authorization and readback of both first-party assets under the approved v1 publication exception. Sync deltas and retire the obsolete capability before archive.
- [x] 3.3 Test the bundled GigaAM GitHub release URL, byte count and hash against verified publication data.

## Evidence for 1.2

The 2026-12-13 archive diagnostic in research/README.md covers 27 recordings with independent machine transcripts. Mutating copies of the report rejected wrong weights, missing and duplicate calls, CPU execution, incomplete coverage, changed audio identity and unstable text. Human-reference evaluation on the pinned snapshot remains open.

## Application release checks still outstanding

Closing this implementation does not grant application distribution acceptance. The original frozen human-reviewed corpus was unavailable and the local app-host verification ran on macOS 27.2.1. Verify the signed package on macOS 15, run the pinned human-reference evaluation, review mixed-language terms and long-input differences, and calibrate word confidence before release. See Docs/gigaam-integration.md. The v1 model-only publication was separately approved without repository-wide immutable releases. Both public files matched local hashes and bytes.
