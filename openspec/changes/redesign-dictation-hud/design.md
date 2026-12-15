# Design

## Context

The [handoff reference](Reference.png) illustrates the relative placement of the caption and microphone. **Keep the current VoicePen microphone, including its slim silhouette and purple-to-warm gradient.** These two user decisions override the blue, wider microphone in the PNG, `Indicator.patch` and sample dimensions. The wallpaper and surrounding empty space are outside the component.

![Layout reference only. The shipped indicator keeps the existing VoicePen shape and colors.](Reference.png)

The working tree already has `DictationPreview`, a latest-only stream consumed by `DictationPipeline`, and a nonactivating `BottomOverlayWindowController`. The current panel changes size on the first draft and selects a screen again on the transition into recording. See [proposal](proposal.md).

## Goals / Non-Goals

Reuse the existing capture, preview and overlay lifetimes. Include startup, capture and the shared processing, completion and error surface. Keep the standard GigaAM streaming eligibility, batch fallback, capture timestamps, latency measurements, meeting UI and all processing controls. No additional inference, stabilization heuristic or settings.

## Decisions

### Keep the microphone intact

Reuse `ListeningMicrophoneIndicatorView` from `RecordingWaveformView.swift`. Do **not** apply `Indicator.patch`. It passes a dry run but changes both the silhouette and palette. Preserve the existing material, highlights, border and vertical theme gradient (purple 0.64, red 0.96, orange 0.78). Keep the centered white bar, display link, cached level provider, 45 ms smoothing and 0.18 fallback. Only bar height responds to sound. Keep the listening accessibility label. Scope any light appearance override to the caption so the microphone retains its theme.

### Fit the bubble inside a stationary window

Use one state-based size definition for SwiftUI and AppKit. Adapt the supplied `VoicePenDictationHUD.swift` layout as follows. All dimensions below are first-build visual targets in macOS points, measured from the top left of the visible composition.

| Element | Target |
| --- | --- |
| Recording window | 424 × 152 including 24 transparent points per side |
| Visible composition | 376 × 104, centered horizontally |
| Caption | Content-sized capsule, up to 376 wide, bottom center at (188, 60) |
| Text | Centered system regular 15, up to 332 wide, one or two lines |
| Existing microphone | 26 × 54 at (175, 50), center (188, 77), overlap 10, protrusion 44 |
| Existing bar | Width 3.2, height 12–48, centered and growing both ways |
| Other states | Fit the same glass bubble to the status and its controls, keeping the bottom center fixed |

The 10-point overlap leaves room for both lines in the compact bubble. The current 112 × 88 wrapper is layout space. Align the actual capsule using its center, without scaling or clipping its effects. Reserve the maximum area in the transparent window only. Grow the visible glass horizontally from the center and upward when text wraps. Shrink on shorter revisions and compact statuses. Avoid font scaling and timer-driven refreshes.

At `recordingStarting`, anchor the panel at the pointer display's visible horizontal center and minimum Y + 28. The microphone bottom is 52 points above the usable lower edge. Keep this anchor into `recording`. Draft updates change only content. If the screen disappears, reanchor on an available display. Keep the anchor through an empty draft while stopping and all following statuses. Release it when hidden or on a fresh press. Standalone loading uses the current pointer display. Keep recording click-through and scope hit-test suppression to the recording HUD so processing Cancel remains usable.

### Compact glass surface and text

Use Clear Liquid Glass on macOS 26+ with no solid tint layer. Use a subtle edge highlight and shadow the lettering for contrast. Use thin material in dark appearance on older systems. Keep the microphone theme independent. Use opaque white and dark lettering for Reduce Transparency or increased contrast. Distinguish provisional fragments with lower opacity. Keep status titles at 14 pt and error details at 12 pt. Replace content in place and keep the progress indicator and Cancel action inside the shared capsule.

### Use the existing snapshot once

Adapt the latest preview at the display boundary into adjacent confirmed and provisional fragments in one main-actor update. The current `TranscribeNativeContext` reads only mutable `full_text`. Pass it entirely as provisional. The two-tone example is for explicit fragment inputs and previews. Never derive confirmation from repeated packets, pauses or the last word. A boundary change alone must refresh styling. Preserve spacing between fragments. Treat whitespace-only input as withdrawal.

Keep the bounded UTF-8 copy and newest-only buffering. Replace the existing 256-character display cap with a single shared budget of up to 512 Swift characters, prioritizing the provisional suffix. Preserve incomplete-byte handling. Render two lines with head truncation and verify the newest words survive wrapping. Keep a draft across silence until replacement, withdrawal or invalidation. Retain the pipeline's session identity, immediate release cleanup and independent complete final result.

## Risks / Trade-offs

- Glass readability varies across desktops → review the actual panel on light and dark backgrounds and both accessibility paths.
- Long mixed scripts can wrap unexpectedly → verify the last words with emoji, unbroken input and 100 lines. Use a measured suffix if head truncation hides the ending.
- Competing active contracts → before implementation reconcile the elapsed-time clause in `add-live-dictation-preview` (“The hypothesis evolves”) and its design with this change. Preserve the rest of the preview contract. If already synced, carry the amendment as a full modified requirement here before coding.
