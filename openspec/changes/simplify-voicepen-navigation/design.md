# Design

## Context

The sidebar is an icon-only glass island. Settings already persist through shared bindings. The menu is native AppKit and rebuilt on demand. The saved audio archive and history database track different data.

## Goals / Non-Goals

Make frequent destinations discoverable and surface recording time and audio usage. Preserve existing capture, recognition, retention, layout chrome and feature flags. Broader tray redesign, completion notifications, error recovery and download cancellation are separate work.

## Decisions

- Keep the existing history route and use Dictations as its visible name. Use the same shortcut mapping for keyboard navigation and help. Keep Modes conditional. Move app information to General and preserve the native About panel.
- Route Command-comma through main window activation and section selection, including when closed. Keep configuration editing in Advanced. Group the existing settings form with a local segmented picker, using the same controller bindings and preserving any existing settings deep links. Keep each page scrollable at minimum window size.
- Sort a display-only list by recognizer family with stable order within each family. Leave the manifest and runtime defaults intact. Bind by model ID. Use a collapsed disclosure for technical metadata. Keep actionable errors, recognition limitations, downloads and meeting diarization controls reachable.
- Read elapsed time from the recording store when building the menu. Use the meeting duration formatter and preserve prompt actions. No ticking status menu subscription.
- Reuse the read-only file enumeration used for pruning on a background task tied to Storage visibility. Refresh on reentry, discard late results and handle errors separately from an empty archive. Keep the existing limit conversion and show measured usage even above the limit.

## Risks / Trade-offs

Command-comma changes a developer shortcut. Retain the explicit config action. Model ranking may look like an automatic recommendation, so keep the selected model and language support prominent. Menu time and storage are snapshots refreshed on opening. This avoids continuous polling and filesystem work during recording.
