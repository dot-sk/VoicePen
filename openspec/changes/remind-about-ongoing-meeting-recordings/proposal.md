# Proposal

## Why

A 30-minute call can leave VoicePen recording private audio for another 90 minutes. The menu bar pulse is easy to miss and the existing warning comes five minutes before the two-hour limit.

## What Changes

- After 15 continuous quiet minutes on either the microphone or the recorded system audio, show a silent, bottom-center Liquid Glass pill with live elapsed time, even when the main window is closed. Hover to reveal the reason and the Keep Recording and Stop actions. Both actions are also available from the menu bar.
- Track each side independently. Café chatter cannot hide a quiet system channel, and a quiet microphone can prompt even while the user listens. Respect existing system audio app filters and retain a timed check for missing readings.
- Leave capture running until an explicit stop or the existing lifecycle ends it. Preserve the final warning and automatic limit.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `meeting-recording-mode` — early reminders, user responses and cleanup during live capture.

## Impact

Meeting source meters, recording state, a small macOS panel and automated tests. No new permissions, dependencies, saved data or changes to transcription.
