# Proposal

## Why

The streaming build and live HUD have been selected as the standard GigaAM dictation experience. A separate binary and launch argument make that choice unavailable to ordinary users.

## What Changes

- Enable streaming and automatic read-only preview on eligible GigaAM v4 dictation in normal Debug and Release builds.
- Bundle the verified 320 ms runtime with the existing weights. Preserve full-recording fallback and single final delivery.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `push-to-talk-dictation-pipeline` uses streaming by default for eligible dictation.
- `native-gigaam-v4-runtime` includes the incremental implementation in the standard package.

## Impact

App routing, native package, smoke checks and local build documentation. No preference, migration, model selection change, meeting change or publication.
