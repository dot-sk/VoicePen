# Proposal

## Why

VoicePen can display an input sampled before the first microphone prompt even after macOS has selected another device. If preprocessing finds no speech, the dictation indicator disappears at Preparing without explaining the missing text.

## What Changes

- Refresh the system input after authorization and when revisiting microphone settings, even if a device notification was missed.
- Keep the current macOS input for new captures. Preserve explicit microphone choices and active recordings.
- Give a brief, non-blocking explanation when dictation preprocessing detects no speech.

## Capabilities

### Modified Capabilities

- `audio-input-selection` covers the current default, selection and capture binding.
- `push-to-talk-dictation-pipeline` covers feedback after preprocessing.

## Impact

Shared local microphone capture, the settings picker and the dictation overlay. No new permission, persistent microphone preference, system setting change or network access.
