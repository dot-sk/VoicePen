# Proposal

## Why

Switching between Russian and English dictation currently requires manual model selection. TinyLID can estimate language before batch recognition.

## What Changes

Add an explicit local development opt-in with installed multilingual fallback. Use existing language preferences per recording and preserve manual and auto behavior. Keep the unapproved detector and model out of distribution.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- push-to-talk-dictation-pipeline — route a completed recording exactly once.
- history-settings-persistence — retain the selected route and effective language.

## Impact

Local detector adapter, dictation preparation, recognition selection, history metadata and automated tests. No streaming, downloads, Meetings changes or production TinyLID dependency.
