## Why

A missing recognizer can make a safely recorded meeting look lost. Long meetings also wait for all recognition work after Stop, even when local inference could have run during capture.

## What Changes

- Deliver recovery UX first for every local meeting recognizer. Allow capture without weights, explain the consequence immediately, then confirm saved audio, its actual retry deadline and the next step once durable.
- Offer an explicit download-and-transcribe action for one saved meeting. Keep the meeting accessible if the user defers or the download fails.
- Run local GigaAM v4 recognition in the background during eligible recordings. Finish the tail after Stop, keep complete-recording fallback and preserve timing, speaker and recovery behavior.
- Keep the existing final transcript workspace. No live captions, automatic downloads, external processing or auto-insertion.

## Capabilities

### Modified Capabilities

- `meeting-recording-mode` — recording without installed ASR weights, recoverable meeting state, scoped continuation and incremental recognition of a continuous meeting timeline.
- `audio-settings-voice-processing` — adapt source levels continuously for incremental meeting recognition. Preserve the existing complete-file profile for batch and retry.

## Impact

Meeting capture and processing, meeting history and recovery, shared model downloads, native GigaAM integration, meeting status and detail views, tests and local performance evaluation. No new model distribution or changes to push-to-talk semantics.

Preserve language changes across sustained pauses and reliable speaker labels around ambiguous words in the incremental meeting path.
