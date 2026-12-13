# Tasks

## 1. Automated contracts before implementation

- [x] 1.1 Cover both 48 kHz scenarios in LiveAudioRecordingClientTests and MeetingPipelineTests. Inject a 12 kHz tone alongside speech-band audio, observe it at the RNNoise frame boundary and verify one suppression pass, 16 kHz downstream output, unchanged system audio and source offsets.
- [x] 1.2 Cover other rates and partial frames in RNNoiseAudioDenoiserTests. Compare irregular buffers with contiguous input at 44.1, 48 and 16 kHz, including a tail marker, delay, duration, conditioning and uninterrupted state across windows.
- [x] 1.3 Cover originals and recovery with distinct processed samples. Verify raw archives, unchanged recovery manifests, at most one derived dictation file and cleanup after success, too-short capture, cancellation and failure.
- [x] 1.4 Cover bypass, failure and cancellation with a missing model, disabled toggle, invalid late output, queue saturation and writer failure. Verify full raw fallback, bounded pending work, cancellation during drain and clean next-session state.
- [x] 1.5 Cover existing choice, fresh install and toggle changes in settings and recording tests. Verify restart, prewarmed capture, changes during recording and independence from Meeting leveling.
- [x] 1.6 Cover 16 kHz Meeting retry with both toggle values in MeetingPipelineTests. Verify only raw microphone chunks can enter suppression and original files remain unchanged.
- [x] 1.7 Replace ActiveChannelMonoMixerTests with capture tests for mono Float32 negotiation at device rate, including a device that exposes multiple inputs. Exercise 16/24/44.1/48/96 kHz, native Int16 fallback, silence and uneven buffers. Verify stable system routing as channel levels change, a single mono stream before the split and 16 kHz output in both modes with suppression on and off.
- [x] 1.8 Cover a format change between recordings with a prewarmed capture. Switch from multichannel to low-rate mono and back. Verify the new format, clean state, duration and existing selected-device disconnect behavior.
- [x] 1.9 Test stale preparation in CoreAudioMicrophoneCaptureTests and both capture clients. Exercise manual and default device changes, same UID with a new runtime ID, Bluetooth reconnect, wake, unchanged warm reuse and consecutive Meetings. Assert correct device and converter selection.
- [x] 1.10 Test failed setup, failed start, delayed first PCM, callbacks during start, missing PCM and successful retry with injected AUHAL and clock. Verify disposal once, retained OSStatus, no false readiness, preserved first buffer and correct timing diagnostics.
- [x] 1.11 Test silence, timestamp gaps, disconnect and stalled callbacks with a controlled clock. Verify loss counters, gain restoration, Meeting failure metadata and isolation from late callbacks during rapid start/stop.
- [x] 1.12 Test short dictation after slow startup and drain, pending release and cancellation in recording and pipeline tests. Verify written-frame duration, minimum length, no saved or transcribed pre-capture interval, and no wait for a late buffer after release.
- [x] 1.13 Exercise delayed microphone readiness with simultaneous Meeting system audio. Verify initial system samples, offsets, existing startup timeout and cancellation of both sources.
- [x] 1.14 Use distinct raw and processed signals to verify the meter and both consumers receive the selected stream once. Verify raw data remains available only for originals, recovery and fallback while suppression succeeds.

## 2. Shared microphone source

- [ ] 2.1 Add monotonic stage timings and frame accounting first. Establish baseline on available hardware before changing startup sequencing. Verify 1.10 and 1.11 diagnostic assertions.
- [x] 2.2 Request mono Float32 from AUHAL and share native-to-mono system conversion across both clients. Remove ActiveChannelMonoMixer and obsolete references. Run recording and Meeting tests for mono routing, metering, duration and writer shutdown. Verify the raw cases in 1.7 and 1.8.
- [x] 2.3 Revalidate cached units and wrappers in both modes and fully dispose on failed startup. Verify 1.9 and failure cases in 1.10.
- [x] 2.4 Separate launch and readiness, bound first-buffer and stall waits, and handle early release, cancellation and source loss. Verify 1.10–1.13 with deterministic clocks and checkpoints.
- [x] 2.5 Derive dictation duration from finalized written frames. Verify 1.12 with different capture rates and unchanged Meeting timing.
- [x] 2.6 Split model lifetime from per-stream state. Implement direct rate conversion, frame carry, tail flush and output conditioning. Pass 1.2 and the processor cases in 1.7.
- [x] 2.7 Add the optional bounded worker, sink finalization and raw fallback to the shared session. Pass 1.4 and verify diagnostics distinguish conversion and inference time.
- [x] 2.8 Wire the shared preference at session start and update Settings label and help. Verify 1.5 and inspect the shared control.

## 3. Consumer cutover

- [x] 3.1 Route dictation through the shared source and remove preprocessing suppression in the same step. Verify dictation cases in 1.1 and 1.3.
- [x] 3.2 Route Meeting capture and recovery through the shared processor, remove chunker suppression and separate temporary processed inputs from raw chunks. Verify Meeting cases in 1.1, 1.3 and 1.6. Run 1.7 and 1.8 across both integrated modes. Verify 1.14 including live meter routing.

## 4. Verification

- [x] 4.1 Run openspec validate denoise-before-downsampling --strict, make test and make build.
- [x] 4.2 Exercise sustained Meeting input with suppression on and off. Record queue high-water mark, memory, stop latency and output duration. Verify no growing backlog, dropped tail or leaked files.
- [ ] 4.3 Supplement automated coverage with available Mac built-in, AirPods Pro, USB microphone, single-microphone XLR interface and wired 3.5 mm headset inputs. For each, record negotiated format, test both modes with suppression on and off, verify intelligible mono, duration and Meeting alignment. Report unavailable hardware separately from tested devices.
- [ ] 4.4 Compare cold and warm Mac and AirPods starts with boost and suppression independently on and off where available. Report latency through first PCM separately from finalization. Exercise reconnect, wake and rapid restarts. Record any remaining device delay without claiming a speedup from synthetic tests.

## Verification notes

- OpenSpec 1.16.0 passed strict local validation for 21 main specs and five active changes. The default make test run passed with 815 tests in 90 suites and 10 opt-in skips. The application build passed.
- Separate manual tests ran with VOICEPEN_MIC_PROBE and VOICEPEN_STRESS_MIC. The selected-device probe discarded audio in memory. It measured AUHAL preparation through first PCM, excluding gain changes, UI and file setup. The first run had suppression off and the next reused preparation with suppression on. MacBook Pro at 48 kHz took 109 and 57 ms. AirPods Pro at 24 kHz took 198 and 37 ms. These paired observations cannot isolate a suppression effect or establish a before/after improvement.
- A 65-second synthetic input at double speed produced 1,040,000 frames per branch. Peak queue occupancy was 10 of 128 buffers. Stop took 1.8 ms direct and 22.8 ms processed. Process peak RSS rose from 56.1 to 71.7 MiB during the combined run.
- Remaining checks are the pre-change baseline, physical end-to-end voice and alignment checks, independent gain/suppression combinations, Bluetooth reconnect and wake. USB microphone, XLR interface and wired headset were unavailable. No audio from the hardware probe was saved.
