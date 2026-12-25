# Tasks

## 1. Align contracts and specify automated coverage

- [x] 1.1 Resolve the timer conflict described in design.md before editing Swift. Validate both affected changes strictly and verify that the updated preview contract still retains level feedback and capture timing.
- [x] 1.2 Cover “Start with no caption” and “First words, pause and withdrawal” in Swift Testing. Assert immediate feedback, capture-only timing, no recording timer, no caption without a stream, first draft, pause, empty replacement and failure returning to indicator-only state.
- [x] 1.3 Cover “Stable placement across displays” with simulated display selection across startup, capture, pointer movement, disconnect and next press. Extend the AppKit smoke check to verify a stable anchor, click-through, focus, selection and clipboard across draft updates.
- [x] 1.4 Cover “Leave recording” in pipeline and presenter tests. Exercise release during startup, release while draining, failure, cancellation, delayed callbacks and restart. Verify cleared drafts, restored processing interaction and working Cancel.
- [x] 1.5 Cover “Mutable hypothesis” and “Adjacent fragments” with adapter tests. Replay the handoff sequence from provisional “Давай обсудим” through confirmed “Давай ” plus revised “обсудим это завтра” to full confirmation. Assert exact spacing, boundary-only revisions, repeated snapshots, punctuation, multiword corrections, Russian, English and emoji.
- [x] 1.6 Cover “Long dictation” in preview and pipeline tests. Verify bounded Unicode-safe endings, split UTF-8 input, newest-only delivery under a slow consumer and an unabridged final result for insertion and history.

## 2. Integrate the recording HUD

- [x] 2.1 Adapt the current snapshot at the presentation boundary. Verify tasks 1.5–1.6 with mutable GigaAM input and synthetic confirmed fragments, without additional recognition or partial writes.
- [x] 2.2 Introduce one recording layout and capture the screen anchor once. Remove draft-triggered panel resizing and repositioning. Verify tasks 1.2–1.4 across startup, capture and non-recording states.
- [x] 2.3 Integrate the caption and existing slim gradient microphone for both recording states. Remove the recording timer refresh. Verify the app target includes the HUD and preview empty, one-line, two-line and long examples with fixed level providers.
- [x] 2.4 Implement glass, material fallback and accessibility surfaces. Check contrast and the unchanged warm microphone against design.md in light and dark appearances. Update Tools/GigaAMStreaming/README.md to describe the HUD and check its smoke commands.

## 3. Verify integration

- [x] 3.1 Run `openspec validate redesign-dictation-hud --strict`, `make test`, `make build` and `git diff --check`. Record results and any unavailable checks.
- [x] 3.2 Run the overlay and pipeline smoke checks with the experimental runtime and public audio. Verify provisional text before release, one complete insertion, no focus change and no added recognizer. Check an ordinary launch stays indicator-only.
- [ ] 3.3 Review real windows against Docs/redesign.html. Check silence, sustained speech, 100 lines, long words, a second monitor, full screen, dark and light desktops, Reduce Transparency and increased contrast. Record available OS coverage, legibility, stationary placement and bar containment.

## 4. Share the glass surface after recording

- [x] 4.1 Cover both status scenarios with Swift Testing, including draft withdrawal, late updates, pointer movement, standalone loading and restart. Exercise the transition and Cancel in AppKit smoke.
- [x] 4.2 Render a single anchored glass bubble for captions and statuses with 17 pt regular text, measured endings, lighter glass treatment and accessible alternatives.
- [x] 4.3 Repeat strict validation, tests, Debug build, signing and public replay. Review synthetic transitions, contrast and long text.

## 5. Approved «Реплика» revision

- [x] 5.1 Cover Delayed capture clock and Cancel a live attempt with Swift Testing for startup, boundary, revisions, silence, exit, cancellation, reduced motion and immediate restart. Keep existing capture, placement and level tests.
- [x] 5.2 Implement the four-stroke capsule, delayed elapsed time and cancellation feedback. Preserve the existing draft and status pipeline.
- [x] 5.3 Run strict validation, make test and make build, then review synthetic renders and transitions.

## Verification notes for the earlier design

- macOS 27.2.1, one display. The AppKit smoke used public audio, a private text field and synthetic drafts. The recording panel retained its frame and click-through behavior while preserving focus, selection and clipboard. Loading, progress, success and error replaced the caption at the same location. A local click on Cancel invoked the processing callback.
- The initial two-line SwiftUI truncation omitted the last paragraph. Measured suffixes preserved the ending in the 100-line, unbroken-word and mixed-language renders. The existing slim microphone and bar stayed inside their bounds at fixed quiet and peak levels.
- Light and dark backdrops and explicit accessibility variants were rendered in test windows. AppKit bitmap caching cannot establish final compositor appearance over arbitrary desktops. Physical display migration, full-screen Spaces, system accessibility switches and macOS 15 remain unverified. Simulated display tests covered selection, removal and restart.
- Both strict OpenSpec validations, `make test` (852 tests), `make build CONFIGURATION=Debug`, `git diff --check` and strict deep signature verification passed. An earlier concurrent test/build run had a single meeting timeout assertion fail. Subsequent sequential runs passed.
- The smoke client checked the ordinary argument gate separately, then ran `--test-overlay --render-examples --pipeline` with the experimental framework. Both warm runs showed a provisional draft after 1.626–1.629 seconds, then one complete insertion 51–68 ms after release. These measurements exclude real hotkeys and external paste. The VoicePen application itself was not launched.

## Verification for «Реплика»

Strict validation, Debug build, 920 unit tests and 19 hosted integration tests passed. Four opt-in model checks skipped missing fixtures. Reviewed synthetic light and dark renders. Clock, cancel, restart and placement transitions were covered by automated checks. The remaining real desktop checks are tracked in 3.3.
