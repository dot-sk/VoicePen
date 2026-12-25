# Design

## Context

[Approved «Реплика»](../../../Docs/redesign.html) supersedes Reference.png and the prior single-bar gradient microphone. Use one stationary, click-through panel and the existing status bubble.

The working tree already has `DictationPreview`, a latest-only stream consumed by `DictationPipeline`, and a nonactivating `BottomOverlayWindowController`. The current panel changes size on the first draft and selects a screen again on the transition into recording. See [proposal](proposal.md).

## Goals / Non-Goals

Reuse the existing capture, preview and overlay lifetimes. Include startup, capture and the shared processing, completion and error surface. Keep the standard GigaAM streaming eligibility, batch fallback, capture timestamps, latency measurements, meeting UI and all processing controls. No additional inference, stabilization heuristic or settings.

## Decisions

### Recording feedback

Use four warm strokes in a dark compact capsule below a separate two-line draft, with the same horizontal center. Each stroke represents 80 ms of the microphone envelope. Keep only the recent 20 ms peaks of the existing voice-band analysis and read four consecutive intervals on each display refresh. Read the cached levels from oldest on the left to newest on the right, with a common height scale and a short release into silence. Expire stale levels and reset between attempts. Keep meter updates out of application state. Preserve the existing panel frame, display selection and status interactions. Keep the clock local to the capture session. Show monospaced elapsed digits from 00:30 without moving the draft. Clear on every exit. Collapse on cancellation only, bypassing motion when requested and invalidating stale completion on restart.

At `recordingStarting`, anchor the panel at the pointer display's visible horizontal center and minimum Y + 28. Use the approved gap below the caption. Keep this anchor into `recording`. Draft updates change only content. If the screen disappears, reanchor on an available display. Keep the anchor through an empty draft while stopping and all following statuses. Release it when hidden or on a fresh press. Standalone loading uses the current pointer display. Keep recording click-through and scope hit-test suppression to the recording HUD so processing Cancel remains usable.

### Compact glass surface and text

Use Clear Liquid Glass on macOS 26+ with no solid tint layer. Use a subtle edge highlight and shadow the lettering for contrast. Use thin material in dark appearance on older systems. Keep the microphone theme independent. Use opaque white and dark lettering for Reduce Transparency or increased contrast. Distinguish provisional fragments with lower opacity. Keep status titles at 14 pt and error details at 12 pt. Replace content in place and keep the progress indicator and Cancel action inside the shared capsule.

### Use the existing snapshot once

Adapt the latest preview at the display boundary into adjacent confirmed and provisional fragments in one main-actor update. The current `TranscribeNativeContext` reads only mutable `full_text`. Pass it entirely as provisional. The two-tone example is for explicit fragment inputs and previews. Never derive confirmation from repeated packets, pauses or the last word. A boundary change alone must refresh styling. Preserve spacing between fragments. Treat whitespace-only input as withdrawal.

Keep the bounded UTF-8 copy and newest-only buffering. Replace the existing 256-character display cap with a single shared budget of up to 512 Swift characters, prioritizing the provisional suffix. Preserve incomplete-byte handling. Render two lines with head truncation and verify the newest words survive wrapping. Keep a draft across silence until replacement, withdrawal or invalidation. Retain the pipeline's session identity, immediate release cleanup and independent complete final result.

## Risks / Trade-offs

- Glass readability varies across desktops → review the actual panel on light and dark backgrounds and both accessibility paths.
- Long mixed scripts can wrap unexpectedly → verify the last words with emoji, unbroken input and 100 lines. Use a measured suffix if head truncation hides the ending.
- Competing active contracts → before implementation reconcile the elapsed-time clause in `add-live-dictation-preview` (“The hypothesis evolves”) and its design with this change. Preserve the rest of the preview contract. If already synced, carry the amendment as a full modified requirement here before coding.
