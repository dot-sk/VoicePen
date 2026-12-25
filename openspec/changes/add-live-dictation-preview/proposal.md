# Proposal

## Why

During a long push-to-talk recording the level meter confirms sound but gives no indication of what GigaAM heard. A local preview lets the speaker spot a misheard term while continuing to dictate, without modifying the target document.

## What Changes

- Enable live preview automatically for eligible GigaAM streams.
- Show a short, read-only draft in the recording overlay as recognition advances. Keep the microphone level visible and measure duration from capture with elapsed time deferred until 30 seconds of capture.
- Keep insertion, commands, history and cancellation on the existing final-result path.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `push-to-talk-dictation-pipeline` gains transient recording feedback from the current stream.

## Impact

Depends on `stream-dictation-during-capture` and the native runtime from `implement-gigaam-native-streaming`. Affects the Swift stream adapter, recording overlay and dictation lifecycle. No additional inference, editor integration, new permissions, release packaging or meeting changes.
