# Proposal

## Why

VoicePen users dictate in other applications and start meetings explicitly in the window. The approved [variant A](../../../Docs/redesign.html) makes capture visible, saved text reusable and personal activity measurable across both workflows.

## What Changes

- Adopt the approved native window, searchable settings and command palette, Quick History, Listik identity and persistent meeting indicator.
- Show a delayed timer and responsive «Реплика» feedback with live drafts. The active HUD change owns capture transitions.
- Add transcript actions, measurable dictionary replacements and local model readiness.
- Replace the weekly headline with a personal activity report, typing calibration and user-initiated PNG export.

## Capabilities

### New Capabilities
- `quick-history` — global recall and safe insertion into the original field.
- `dictation-activity` — calendar, comparative insights, calibration and export.

### Modified Capabilities
- `main-window-activity-bar-navigation` — persistent recording access, keyboard commands and search.
- `meeting-recording-mode` — one live indicator across surfaces.
- `push-to-talk-dictation-pipeline` — replace the single-bar constraint with continuous input feedback.
- `shared-transcript-workspace` — collapsible library, focused search, saved dictation actions.
- `custom-dictionary-normalization` — local rule usage.
- `history-settings-persistence` — updated Home periods and saved calibration.
- `local-transcription-model-handling` — residency and observed throughput.

## Impact

AppKit windows and menus, SwiftUI surfaces, local settings, usage summaries and resources. Keep existing recognition, permissions, retention, routing and distribution. No network service or new dependency. Work in testable stages, preserving concurrent changes.
