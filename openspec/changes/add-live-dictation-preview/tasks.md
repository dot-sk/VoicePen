> Historical Debug checks are superseded by [standard build verification](../configure-gigaam-streaming/tasks.md).

## 1. Automated coverage before implementation

- [x] 1.1 Cover automatic preview with the Debug streaming flag and no preview without it. Preserve stream eligibility tests.
- [x] 1.2 Cover recording without a draft and evolving hypotheses with fake stream snapshots. Include cold and unsupported models, empty revisions, repeats, corrections, Russian, English terms, emoji and long input.
- [x] 1.3 Cover slow display with deterministic checkpoints. Hold the consumer, confirm bounded newest-only delivery and verify audio and finalization continue.
- [x] 1.4 Cover release and normal processing with pipeline spies. Verify no draft delivery to insertion, clipboard, commands or history and one ordinary final result even after dictionary replacement or route change.
- [x] 1.5 Cover preview read failure, stream failure and overflow separately. Assert stream completion or batch fallback as appropriate and immediate draft cleanup.
- [x] 1.6 Cover discard and restart with start failure, capture failure, cancellation, short input, silence, delayed hide and stale callbacks during a later attempt.
- [x] 1.7 Extend the local native Swift smoke test to require partial text before EOF and identical final output with preview enabled and disabled. Add a macOS focus test with a disposable text field and unchanged selection during preview.

## 2. Implementation

- [x] 2.1 Remove the Recognition control and persistence. Use the existing Debug launch flag for preview.
- [x] 2.2 Copy changed native hypotheses on the existing stream path, bound pending display updates and isolate preview errors from recognition.
- [x] 2.3 Bind overlay updates and teardown to the active recording. Stop preview before draining the recognizer and reject stale callbacks.
- [x] 2.4 Render the read-only ending in the existing panel while retaining the recording indicators and nonactivating behavior.

## 3. Verification

- [x] 3.1 Run strict OpenSpec validation, make test, make build and the experimental Swift smoke test against the streaming framework.
- [ ] 3.2 Review the overlay with short and long mixed-language speech, multiple displays and full screen. Verify cancellation, target focus, clipboard and single final insertion with real push-to-talk.
- [x] 3.3 Compare first visible draft, recording startup, fallback rate and release-to-insertion with preview on/off. Document aggregate results and limitations without storing draft text.

[Local replay results and outstanding desktop checks](../../../Docs/gigaam-native-streaming.md#live-preview-15-декабря-2026)
