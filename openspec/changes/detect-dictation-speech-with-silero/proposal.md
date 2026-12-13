# Proposal

## Why

Noise can pass the current energy check and produce text. Default Silero segmentation also loses real short words.

## What Changes

Use the bundled peak detector for dictation after replaying production recordings. Retain the current energy check for fallback and trimming.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- push-to-talk-dictation-pipeline — determine speech presence locally.

## Impact

Dictation preprocessing, offline measurement and Swift tests only. No change to Meetings, recording or ASR settings.
