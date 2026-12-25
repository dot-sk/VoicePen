# Tasks

## 1. Microphone selection
- [x] 1.1 Cover first launch, missed notifications and the return to a previous input in AppControllerTests. Cover live default resolution and coalescing in AudioInputDeviceProviderTests.
- [x] 1.2 Refresh the displayed choice at permission, activation, wake and settings boundaries. Preserve manual choices.

## 2. Feedback
- [x] 2.1 Cover capture-time identity in LiveAudioRecordingClientTests, no-speech handling in DictationPipelineTests and superseding attempts in overlay tests.
- [x] 2.2 Show temporary feedback with the recorded input when available. Retain the existing archive, cancellation and no-insertion paths.

## 3. Verification
- [x] 3.1 Run strict validation, focused regression tests, make test and make build. Check the rendered hint with synthetic devices and record hardware limitations.

## Verification notes

- The first-grant and unreported-change tests reproduced stale device information before the fix. The capture resolver already returned the new system input.
- The focused run passed 124 tests. The full run passed 966 tests. The Debug build succeeded.
- A hosted check matched the system input on the test Mac and rendered the hint with synthetic microphone names. No sound was recorded, no system settings were changed and the reported camera was not physically tested.
