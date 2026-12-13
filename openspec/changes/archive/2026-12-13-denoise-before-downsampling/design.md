# Shared microphone source

## Context

LiveAudioRecordingClient and MeetingAudioSources currently convert device input to 16 kHz separately. LiveAudioPreprocessingClient consults the dictation preference later, while MeetingAudioChunker receives a denoiser unconditionally. Changing only the denoiser would leave both upstream conversions intact.

## Goals / Non-Goals

Give both consumers the same microphone contract. Keep AUHAL device handling, input boost, metering, Meeting system capture, voice leveling and ASR policy independent.

## Decisions

### Ownership

```text
Selected device → input-only AUHAL → ordered mono Float32 at device rate
  └─ MicrophoneSourceSession
       ├─ private original → 16 kHz mono → archive / recovery / fallback
       └─ consumer path
            ├─ on  → 48 kHz → RNNoise → 16 kHz mono
            └─ off → 16 kHz mono (reuse original)
                 ↓
            meter + transcription input
                 ├─ dictation preprocessing
                 └─ Meeting mastering with separate system audio
```

- Keep device selection, idle preparation and callback draining in CoreAudioMicrophoneCapture. Keep hotkeys, boost, metering UI, Meeting offsets and system capture in their current owners. Neither low-level AUHAL nor the signal processor needs to know the recording mode.
- Both LiveAudioRecordingSession and the Meeting microphone client delegate buffer handling to the same MicrophoneSourceSession. Normalize to mono once before branching. The same source feeds the private original and the optional suppression stage.
- Snapshot the existing preference at recording start, even with a prewarmed device. Pass a configured session factory through AppController wiring. Keep settings access out of audio callbacks. Update the toggle label and help for both modes.
- Share the bundled model, with independent stream state for each recording or segment. Split the whole-array RNNoise wrapper into frame processing and stream adaptation. Calling the current process method per callback would reset model state and pad every buffer.

### Input formats and mono conversion

Use the actual format negotiated by CoreAudioMicrophoneCapture for the selected device. A Mac microphone, AirPods Pro, an XLR interface and a wired 3.5 mm headset can expose different formats. Never select a conversion path by device name or force the hardware to 48 kHz. Preserve the existing device selection and gain contracts.

Request one Float32 channel on the AUHAL client side at the device rate, using the default channel mapping. If rejected, retain native PCM capture and use the existing stateful AVAudioConverter path to produce mono Float32 at that rate off the realtime callback. Skip conversion for compatible buffers. Remove ActiveChannelMonoMixer from both paths. No channel scanning, RMS-based routing or manual channel selection.

The supported case is a single microphone on the system-provided mono path. With multiple physical inputs, [Apple TN2091](https://developer.apple.com/library/archive/technotes/tn2091/_index.html) describes channel routing without automatic active-input selection. An unmapped microphone may produce silence. Silence remains valid PCM and never triggers remapping. A native 48 kHz stream needs no input resampling. Convert other rates directly to 48 kHz only for suppression.

Telegram macOS at 46a3378e (AudioRecorder.swift and ManagedAudioRecorder.swift) uses direct mono, ordered delivery, partial packet carry and disposal after failed start. Reuse the latter lifecycle and buffering principles. Its nominal rate write, Int16 encoder packets and PCM tap registry serve a different contract. VoicePen needs only the RNNoise frame size and existing sinks.

### Prepared capture and startup

- Keep CoreAudioMicrophoneCapture responsible for AUHAL lifetime. Share the implementation across modes with independent session state. Before reusing a prepared unit validate selected UID, current runtime device ID, rate, channel count and layout/PCM format. Invalidate stale units and dependent converters together, including after wake and reconnect. Avoid unconditional teardown of a valid warm device. Apply selection changes after an active attempt ends. Never keep a microphone running in idle.
- Cover both early returns in prepare() and LiveAudioRecordingClient's cached PreparedAudioCapture. Meeting currently stops and reuses a unit outside dictation invalidation. Revalidate at each new capture even without a settings notification.
- Install a per-attempt first-buffer signal before starting. Serialize lifecycle changes off the realtime thread. Avoid holding a callback lock across AudioOutputUnitStart, stop or drain. On setup or start failure clear the callback, uninitialize as applicable, dispose once and clear cached wrappers. Preserve the failing operation and OSStatus.
- Separate requesting start from waiting for a successful nonempty render. Keep pre-capture feedback until both start success and PCM arrival. Preserve that first buffer even if it arrives during start. Race readiness against cancellation and a monotonic deadline. A release while pending must resolve promptly, restore gain and discard late data. A late start completion must clean up its own unit only.
- Start both Meeting sources before awaiting microphone readiness, within the existing ten-second total startup budget. Keep source offsets on a common capture clock, accounting for actual first sample time. Do not shift delayed microphone audio to zero or delay system capture waiting for PCM. Cancel both on startup failure.
- Use an injectable clock outside the callback to detect missing first data and stalled delivery. Start with a ten-second startup budget and a five-second no-buffer interval for active capture, then verify against device traces. Any positive frame count resets liveness, including silence. On loss, fail dictation and restore gain, or publish failed Meeting source health for the existing stop and incomplete-source path. Disarm monitoring before normal drain. Keep RNNoise failures separate from lost input.

### Timing and verification

Count successfully written raw mono frames after drain and divide by the actual writer rate for RecordingResult.duration and minimum duration. Keep wall dates for history and the Meeting timeline separate. Use monotonic timestamps for push-to-talk acceptance, gain, queue wait, preparation or reuse, file setup, AudioOutputUnitStart entry and return, first PCM, release and finalization. Record counts at input, conversion and write boundaries in their own rates. Use valid sample timestamps to identify gaps and report unknown loss separately. Aggregate diagnostics off the callback without audio content.

Keep the existing serial callback handoff. No DSP, synchronous I/O or logging in the render callback. Measure contention, allocation and backlog before introducing a pool or ring buffer. Bound optional suppression work independently of raw capture. Compare cold and warm starts before and after the change. Optimize only measured avoidable work, without assuming Bluetooth activation can be eliminated.

### Stream lifetime

1. Start a session with the actual input format and injected output sinks. Off means a single direct 16 kHz path. At 48 kHz skip input resampling entirely. Otherwise use a stateful converter directly to 48 kHz.
2. Keep the original private. Feed the live meter from post-RNNoise mono when enabled, before file-wide gain adjustment. Use direct mono on bypass or fallback. Queue owned input buffers in order on a bounded suppression worker outside the realtime callback. Carry incomplete frames and converter state across buffers. Never wait for inference under a capture lock.
3. On stop, freeze the end timestamp before draining. Drain accepted work, flush converters and the model tail once, compensate measured delay and discard padding. Compare against raw frame count before intentional trimming. Reject materially incomplete results.
4. Finalize only complete processed output. On overload, invalid samples, model or processed writer failure, discard the entire affected processed stream, log once and return the raw source. Raw capture errors keep existing failure semantics. On cancellation invalidate pending work, close sinks and remove owned temporary data.

### Output and file ownership

Return a raw reference plus an optional processed reference with one resolved transcription input. Avoid a Boolean that asks consumers to decide whether to denoise again.

- Dictation keeps RecordingResult.url as the original. Feed conditioned 16 kHz samples into LiveAudioPreprocessingClient before clarity and trimming so it still writes at most one derived transcription file. Reuse whole-recording conditioning. Keep the saved-audio scheduling path on the original.
- Meeting keeps MeetingRecordingResult.chunks raw for archiving and MeetingRecoveryAudioStore. Carry processed alternatives only in the transient source result, with matching offsets and durations. Resolve them before calling master. Keep Codable chunk manifests unchanged. Include both sets in temporary cleanup, respecting ongoing archive reads.
- For long Meetings use bounded conditioning windows as in the current chunker, independent of callback boundaries. Keep model and converter state continuous across windows. Condition each complete window before 16-bit PCM storage, retaining peak diagnostics. Never stage a full Meeting in RAM or write a 48 kHz recording.
- Meeting retry snapshots the current preference and feeds only raw recovery microphone chunks through a file adapter to the same suppression processor. This is the unavoidable 16 → 48 → 16 case. System chunks pass through unchanged.

### Cutover

Extract and verify the shared raw path first. Switch each mode together with removal of its old denoiser call. Remove the provider from LiveAudioPreprocessingClient and the suppression stage from MeetingAudioChunker. Preserve existing timing diagnostics at the new owner. Avoid a second feature flag or a new general-purpose audio graph.

## Risks / Trade-offs

- Capture-time CPU and extra temporary storage when enabled → keep raw capture independent, stress sustained input and verify bounded queues and cleanup.
- A retry from 16 kHz cannot recover original bandwidth → retain compatibility without promising identical recognition.

## Migration Plan

Reuse the existing preference key and off default. No audio migration. Reverting the source wiring leaves existing originals and recovery files readable.
