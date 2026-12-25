# Proposal

## Why

People have to guess what Sessions contains, scan unrelated preferences and read model diagnostics to find common actions. Recording time and the amount of audio using the storage allowance are hard to check at a glance.

## What Changes

- Label dictation history Dictations, show existing shortcuts in sidebar help and move About content to Settings while retaining the macOS About command.
- Group Settings into General, Dictation, Meetings, Storage and Advanced. Open Settings with Command-comma and keep direct configuration access in Advanced.
- Present GigaAM and Nemotron ahead of Whisper with technical details collapsed. Preserve model selection and recognition defaults.
- Show elapsed recording time on tray opening and saved audio usage beside its limit.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `main-window-activity-bar-navigation` covers shortcut discovery and settings navigation.
- `developer-mode-user-toml-config` updates the sidebar order contract and configuration access.
- `local-transcription-model-handling` covers the model picker and detail disclosure.
- `meeting-recording-mode` covers elapsed time in the status menu.
- `saved-original-audio` covers usage reporting against the archive limit.

## Impact

Changes are local to macOS navigation, settings, model presentation, archive accounting queries and the status menu. Existing settings, model files, shortcuts for sections, recording controls and storage policy remain compatible. No new dependencies or data migration.
