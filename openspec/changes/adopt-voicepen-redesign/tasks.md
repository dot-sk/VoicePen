# Tasks

## 1. Capture feedback
- [x] 1.1 Validate this change, redesign-dictation-hud and add-live-dictation-preview strictly. Map the modified microphone and sustained-speech scenarios to VoiceBandAnalyzerTests and LiveRecordingMeterTests and add clock, cancellation and reset coverage in the HUD change before Swift edits.
- [x] 1.2 Implement «Реплика» following redesign-dictation-hud section 5. Verify the four strokes, timer, live captions and cancellation on the existing overlay path.
- [x] 1.3 Cover the microphone indicator, accent travel, steady signal, silence, missing samples and immediate restart in deterministic Swift Testing cases. Drive the four strokes from successive real intervals and review the rendered waveform.

## 2. Window and meetings
- [x] 2.1 Cover N1–N5 and the modified persistent-panel scenario with navigation, command-routing, setting-filter and AppKit focus tests. Retain the existing sidebar and native window regression suite.
- [x] 2.2 Implement variant A window shell, searchable single form, palette, feature flags, shortcuts and date help. Apply the approved icon, About, menu silhouette and Listik states with accessibility fallbacks.
- [x] 2.3 Cover M1–M4 and bottom-panel replacement with meeting-store, reminder and AppKit panel tests for switching apps, silence, invalid readings, stop, failure and restart.
- [x] 2.4 Move live status into one upper-right control, preserving consent, stop, processing, deadline, recovery and simultaneous push-to-talk.

## 3. History and dictionary
- [x] 3.1 Cover T1–T4 with workspace, selection, local find, row action and dictionary draft tests. Preserve selected-copy precedence and lazy text loading.
- [x] 3.2 Implement library and inspector toggles, transcript find, contextual actions and selection-to-rule confirmation.
- [x] 3.2a Cover T5 in TranscriptReviewTextTests with timed, speaker-only and plain meetings, selected copy, Unicode and find offsets. Match both native transcript workspaces to the approved library, reader, toolbar and inspector. Review synthetic dictations, meeting transcripts, recording and compact layouts.
- [x] 3.3 Cover Q1–Q4 with injected shortcut, focus, history, clipboard and insertion tests plus a native focus integration test.
- [x] 3.4 Implement global recall panel, command routing, original-target validation and explicit copy fallback.
- [x] 3.5 Cover D1–D4 with normalizer and persistence tests including preview, meeting segments, reruns, missing history and write failure.
- [x] 3.6 Add per-rule counters, last usage, inactivity and phrase testing using the existing dictionary path.

## 4. Activity and models
- [x] 4.1 Cover H1–H2 and A1–A6, A8 with cached-summary, migration and clock tests including midnight, DST, leap day, deletion, partial data, empty baselines, invalid calibration and negative savings. Run existing persistence tests for all retained scenarios.
- [x] 4.2 Implement cached metrics, comparisons, calendar, weekly recap, personal records, latency and typing calibration.
- [x] 4.3 Cover A7 with export payload, PNG decode, cancellation and write failure tests, then implement preview and local save.
- [x] 4.4 Cover L1–L2 with runtime transition and paired timing tests. Implement readiness and normalized cost without loading models on inspection.
- [x] 4.5 Cover A9 in DictationActivityTests for partial coverage, missing timing, equal times and changes to the typing baseline. Restore the time comparison and break-even speed from variant A.

## 5. Release checks
- [x] 5.1 Reconcile related deltas in sync order. Run strict OpenSpec validation, make test and make build. Run applicable native integration checks.
- [ ] 5.2 Review synthetic screenshots and interaction states against Docs/redesign.html, including light/dark, keyboard, accessibility, narrow windows, external focus, Spaces and concurrent capture. Record limitations and resolve discrepancies.

## Verification notes

- Reviewed the time comparison in a hosted Activity window with synthetic history at 920 × 560 and 1100 × 632. Checked both appearances, missing and partial measurements, equal times, savings and extra time. Clicks changed the baseline, the focused slider accepted single-wpm arrow adjustments and Escape dismissed calibration without changing the speed. Keyboard focus was set directly for the arrow check. Full keyboard navigation and VoiceOver remain unverified.

- The first redesign unit run passed 920 tests. Hosted AppKit checks passed 19 tests. Four opt-in GigaAM, Nemotron and Whisper checks were skipped because model fixtures or the English corpus were missing.
- The meeting retry test uses a synthetic recorder and disables audio leveling in its temporary settings. This keeps hardware initialization out of the menu and recovery check. Live microphone, external insertion and model performance need separate verification.
- Rendered the actual SwiftUI root in an offscreen panel with synthetic history at 980 × 620 and 920 × 560. Reviewed dark Activity and Meetings and light Settings. Removed duplicate titles and empty states, adjusted the neutral surfaces and selection contrast, and checked the compact calendar at minimum width. Separate synthetic previews covered both HUD backgrounds, meeting duration and quiet reminders.
- AppKit exercised menu and palette actions, panel transitions, Escape, settings search, capture feedback and recovery. Physical monitor and full-screen Spaces changes, VoiceOver, system motion and transparency settings, sustained simultaneous real capture and live pointer response are still open under 5.2.

- The transcript and waveform pass completed 947 unit tests and 19 hosted integration tests. Four optional tests skipped without model fixtures or the English corpus. The isolated Debug build and deep signature verification passed. Reviewed isolated AppKit windows with synthetic dictations and meetings at 920 × 560 and 1100 × 670 content sizes in both appearances. Checked empty, missing audio, selected text, reflow, long text, both inspector tabs, active recording, a clickable timer and processing progress. Command-F reopened the library, Escape cleared its filter and Return advanced the highlighted match in a 120-match transcript.
- A four-second native HUD render with synthetic PCM showed a transient move from right to left, equal levels on a steady sound, release to silence and a cleared history on restart. The render used no microphone input.
