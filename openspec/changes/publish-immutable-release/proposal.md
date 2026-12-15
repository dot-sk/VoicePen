## Why

GitHub locked the v1.14.0 prerelease before its ZIP could be attached.

## What Changes

Stage the signed ZIP on a draft before publishing. Keep the existing prerelease and Sparkle distribution channels.

## Capabilities

### Modified Capabilities

- `github-release-auto-updates` — require an attached archive before publication.

## Impact

Tagged release workflow and configuration tests only.
