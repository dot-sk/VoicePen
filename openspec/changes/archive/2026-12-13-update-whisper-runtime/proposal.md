# Proposal

## Why

VoicePen's bundled Whisper runtime is one patch release behind upstream. Refresh the official binary while preserving the existing transcription contract.

## What Changes

- Pin the official b5907 XCFramework associated with the v1.9.6 release and verify its digest.
- Update the native runtime identity assertion and document binary provenance.

## Capabilities

No spec-level behavior changes. The existing `local-transcription-model-handling` requirement "Bundled Whisper runtime upgrades preserve installed transcription features" already covers installed Q5/Q8 models, Metal, timestamps, confidence, diagnostics, and backend coexistence.

## Impact

The local Whisper package, runtime verification test, and provenance documentation change. Model files and app-facing APIs remain compatible.
