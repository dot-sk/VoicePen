## Why

The Pages deployment for v1.14.1 failed to find the completed artifact. Republishing an immutable release would fail.

## What Changes

Allow a maintainer to retry just the deployment of the existing signed feed.

## Capabilities

### Modified Capabilities

- `github-release-auto-updates` — independently retry Pages publication from a tagged run.

## Impact

A manual GitHub Actions workflow. No app, release asset or signing changes.
