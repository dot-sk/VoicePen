# Proposal

## Why

Repeated Nemotron English Core ML loads took 22–23 seconds in the M1 Max switching experiment. The bundled transcribe.cpp framework already ran Nemotron Q8_0 on Metal with 29–60 ms reloads while alternating with GigaAM, making a single native execution path worth validating in Release.

## What Changes

- Replace the English ASR Core ML adapter, streaming-file harness and multi-file installer with offline transcribe.cpp recognition and a verified GGUF. Share native infrastructure with GigaAM while keeping model-specific capabilities and validation independent.
- **BREAKING** Existing Core ML weights require a one-time confirmed replacement download. Retain the selected model ID, language preferences and historical metadata. Preserve the prior installation until successful replacement.
- Publish versioned weights and redistribution notices through VoicePen GitHub Releases after acceptance. Verify public downloads before enabling the manifest entry.
- Keep English greedy recognition, final-only results and existing UI capabilities. Exclude automatic routing, live streaming, new timestamps, Whisper changes and meeting diarization changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `local-transcription-model-handling` — GitHub delivery, migration, publication and complete offline input instead of mandatory streaming padding.
- `transcription-model-loading` — verified native execution and safe model switching across the shared runtime.

## Impact

Affects the ASR adapter and installer, bundled manifest, shared native package validation, app wiring, model release tooling, tests and documentation. FluidAudio stays for speaker diarization. The change requires a new model release and a backend decision record. No application release is included.
