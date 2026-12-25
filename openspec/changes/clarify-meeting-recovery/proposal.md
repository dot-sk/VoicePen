## Why

A failed meeting can show raw model paths in a transcript editor. A user who requests transcription cannot tell whether installation led to processing.

## What Changes

Show a recovery action for an empty failed meeting, expose actual download progress, and hand the confirmed meeting to processing immediately upon successful installation.

## Capabilities

### Modified Capabilities

- `meeting-recording-mode` — recovery state and installation handoff
- `local-transcription-model-handling` — download overlay progress

## Impact

Meeting history presentation, model download and meeting stores, local HUD. No migration or additional audio access.
