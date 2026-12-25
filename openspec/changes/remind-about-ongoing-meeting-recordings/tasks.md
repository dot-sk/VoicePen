# Tasks

## 1. Activity and timing

- [x] 1.1 Add Swift Testing cases with injected time for Quiet after a call and Conversation continues or resumes. Verify no prompt at 10:00 or 14:59, one at 15:00, independent resets, no pooling across sides and no early prompt during two hours of regular two-way activity.
- [x] 1.2 Cover Unreliable readings and Overlapping triggers with synthetic fixtures. Verify stale samples, sleep gaps, independent 30-minute fallbacks, quiet taking priority, in-place changes and dismissal after the last trigger clears.
- [x] 1.3 Test One side stays quiet and System audio follows the recording filter. Verify a quiet listener microphone, solo presenter, café chatter and included versus excluded playback under the effective capture settings.
- [x] 1.4 Add freshness and source-specific activity classification to the existing metering path and implement the timing policy. Pass 1.1–1.3 and check isolated clicks versus sustained audio on each meter.

## 2. Recording lifecycle

- [x] 2.1 Test No response, User continues and User stops with a fake presenter. Assert a single persistent prompt, suppression through 30 minutes with eligibility rechecked at expiry and one ordinary stop despite duplicate actions.
- [x] 2.2 Test Capture ends or changes and Limit takes priority. Verify stop, failure, cancellation, stale callbacks, immediate restart, final warning during suppression or presentation, and unchanged automatic stop.
- [x] 2.3 Integrate policy and session-scoped actions into MeetingRecordingStore. Pass 2.1–2.2 alongside existing recording limit tests.

## 3. Presentation

- [x] 3.1 Add automated macOS integration coverage for Quiet after a call and both user actions. Verify closed-window presentation without notification access or focus changes, elapsed time, correct quiet source identification, content privacy, accessible actions and menu routing.
- [x] 3.2 Cover Inspect the reminder and Access actions without hovering with automated interaction tests. Verify compact clicks cannot stop capture, hover remains active across controls, exit collapses without snoozing, and keyboard menu actions resolve to the current session.
- [x] 3.3 Wire a silent nonactivating panel and native menu actions through the app facade. Pass 3.1–3.2 and verify the compact and expanded states preserve keyboard focus in another app.
- [x] 3.4 Review screenshots of the bottom-center pill and expanded controls on bright and dark backgrounds. Check Liquid Glass and fallback readability, reduced motion and transparency, the hour transition, full-screen placement and simultaneous dictation HUD visibility.
  - Reviewed seven hosted simulation renders. Forced fallback material and accessibility paths on the current Mac and simulated full-screen geometry using the display bounds. Native older macOS and separate full-screen Spaces remain unverified.

## 4. Integration checks

- [x] 4.1 Run `openspec validate remind-about-ongoing-meeting-recordings --strict`, `make test` and `make build`. Confirm all succeed.
