# Upgrade FluidAudio runtime

## Why

FluidAudio has shipped native runtime fixes since VoicePen pinned 0.17.7. Updating the runtime must preserve verified installed models and local-only operation.

## What Changes

- Pin FluidAudio 0.18.7 and explicitly retain its diarization subsystem.
- Identify the upgraded English runtime while accepting the previous compatible completion marker for identical model assets.
- Preserve the existing local model files, decoder policy and diarization behavior.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `local-transcription-model-handling` — compatible Nemotron runtime upgrades preserve installed models and reject unrelated installation identities.

## Impact

The native adapter dependency, package lockfiles, English runtime identity, installation compatibility and focused tests. No new models or remote download behavior.
