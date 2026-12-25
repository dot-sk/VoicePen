## Why

With the main window on another desktop, the dictation HUD can be missing from the working Space.

## What Changes

Show the HUD on the active Space at press time and follow Space changes while feedback is active.

## Capabilities

### Modified Capabilities

- `push-to-talk-dictation-pipeline` keeps recording feedback visible across Spaces.

## Impact

Only the AppKit overlay and its tests change. Capture and insertion remain unchanged.
