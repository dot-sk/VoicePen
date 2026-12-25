# Design

## Context

[Approved variant A](../../../Docs/redesign.html) and its local CSS, JS and mascot assets are the review reference. The approved redesign takes precedence over conflicting earlier designs. Keep Home as the first Activity destination shown in the approved prototype. Retain the current destination on window reopen. Demo content, fixed dates, simulated clipboard and browser controls stay in the prototype.

## Goals / Non-Goals

Preserve dictation in the focused app with the window closed, incremental text revisions, explicit meeting start, native controls, permissions and the deployment target. Keep the existing recognizers, model routing, recovery and local storage. No server, global state framework or automatic publishing.

## Decisions

1. Reconcile add-live-dictation-preview and redesign-dictation-hud first. A local recording clock drives the 30-second disclosure, independent of draft arrivals and audio callbacks. Four peach strokes trace the recent microphone envelope from oldest to newest, independently of the live draft above them. Cancel collapses feedback without delaying cancellation. Reduce Motion hides immediately.
2. Build the AppKit window around one native traffic-light area, one SwiftUI icon rail, and existing feature owners. Use the six template SVGs from the prototype. Group the meeting waveform and dictation microphone above Activity (ascending bars), Dictionary (open book) and Models (layers). Keep Settings (sliders) at the bottom. Replace the waveform with the live meeting status during recording and processing. Apply Liquid Glass selectively to controls and navigation with legible fallback materials. Replace the bottom meeting panel with a single upper-right indicator. Use the existing quiet reminder logic and an external nonactivating panel when working elsewhere. Keep NSStatusItem and native menus. Reuse actions in the palette, avoiding duplicate settings paths.
3. Reuse the transcript workspace for Meetings and Dictations. Preserve lazy payloads, local selection and read position during pane changes. Give Quick History its own temporary panel and original focus target. Resolve by ID on use. Never paste into a new target after focus loss. Use Control-Shift-H to avoid the default Option dictation trigger and report registration conflicts.
4. Keep normalization deterministic. Collect replacement counts per rule ID with the result, persist aggregates off the capture path in local storage, and count previews and reruns. Never infer past use from retained text. Use 90 days as the inactivity threshold demonstrated in the prototype.
5. Extend cached history summaries using local calendar boundaries. Separate net estimates from legacy gross typing milestones. Exclude missing pairs from derived metrics and show coverage. Calibrate using five typed characters per word. Export the same 30-day snapshot locally with Listik via a save panel. Reuse the runtime store for actual readiness, never load a model to check it.
6. Use the approved pixel artwork for the Dock, empty states and About. Keep Listik recognizable in every menu bar state. Draw a monochrome pixel silhouette with the folded corner, face and pencil. Keep status marks separate from the face. The red recording dot belongs to meeting capture and stays visible during simultaneous dictation. With Reduce Motion the dot stays steady. Keep gaze and character animation in the visible window and the external dictation HUD character-free.

### Transcript layout

Both libraries use a full-height dated list and a single toolbar in the reading pane. Place the recording action at the trailing edge. Let the date and duration introduce the transcript, with a centered reading column, proportional body text, quiet timecodes and speaker labels. Keep precomputed totals and search within reach. Use Overview and Processing in the inspector. Preserve the underlying text and existing copy, recovery and recording actions. Replace the recording action with stage, elapsed time and cancellation while processing. Keep the four-stroke microphone history and the meeting timer independent.

## Risks / Trade-offs

- Navigation delta builds on simplify-voicepen-navigation. Sync that baseline first and apply this replacement last. The new positions and activity periods win during reconciliation. Keep the quiet detection and deadlines in remind-about-ongoing-meeting-recordings. Keep follow-active-dictation-space behavior.
- Main specifications contain long requirements. MODIFIED blocks carry all unaffected scenarios for lossless sync. Recheck concurrent deltas before syncing. Preserve unrelated working tree changes.
- Use Swift Testing for policies and injected clocks, AppKit integration tests for focus and commands, synthetic screenshots for visual checks. Compare both appearances, short and long content, keyboard navigation, VoiceOver, Reduce Motion and transparency, narrow and wide windows and multiple Spaces. Do not treat compilation as visual acceptance.
