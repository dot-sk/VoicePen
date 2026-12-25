# Proposal

## Why

The current full-width subtitle strip separates live text from the microphone indicator. A single anchored recording HUD lets the speaker follow both without shifting attention as words arrive or change.

## What Changes

- Show one stationary microphone indicator from push-to-talk startup, including recordings without streaming. Show elapsed time starting at 30 seconds of actual capture and collapse on cancellation.
- Reveal a content-sized caption of up to two lines above the indicator on the first readable draft. Use the approved four-stroke «Реплика» treatment.
- Show confirmed and provisional text only as supported by the input. Treat the current mutable GigaAM snapshot as entirely provisional.
- Keep the overlay on the display chosen at press time through capture, even when the pointer moves. Preserve focus and normal processing controls. Reuse the same anchored glass bubble for processing, completion and errors, replacing the caption in place.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `push-to-talk-dictation-pipeline` gains a unified recording HUD with session-bound placement and draft presentation.

## Impact

Affects the recording views, panel placement, preview adapter and their tests. Builds on `add-live-dictation-preview` and supersedes its separate subtitle strip. Streaming eligibility, model choice, audio capture, duration accounting, final insertion, history and meetings stay unchanged. No new settings, permissions, dependencies or native API changes.
