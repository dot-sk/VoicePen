# Proposal

## Why

The current full-width subtitle strip separates live text from the microphone indicator. A single anchored recording HUD lets the speaker follow both without shifting attention as words arrive or change.

## What Changes

- Show one stationary microphone indicator from push-to-talk startup, including recordings without streaming. Remove the elapsed timer from the recording overlay.
- Reveal a content-sized caption of up to two lines above the indicator on the first readable draft. Keep the existing VoicePen warm gradient on the microphone, overriding the blue reference.
- Show confirmed and provisional text only as supported by the input. Treat the current mutable GigaAM snapshot as entirely provisional.
- Keep the overlay on the display chosen at press time through capture, even when the pointer moves. Preserve focus and normal processing controls. Reuse the same anchored glass bubble for processing, completion and errors, replacing the caption in place.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `push-to-talk-dictation-pipeline` gains a unified recording HUD with session-bound placement and draft presentation.

## Impact

Affects the recording views, panel placement, preview adapter and their tests. Builds on `add-live-dictation-preview` and supersedes its elapsed-time display and separate subtitle strip. Streaming eligibility, model choice, audio capture, duration accounting, final insertion, history and meetings stay unchanged. No new settings, permissions, dependencies or native API changes.
