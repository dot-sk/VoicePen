---
id: ADR-0017
status: accepted
date: 2026-12-25
---

# Keep local automation behind the running app

## Context

Local assistants need history, model inference and user-approved actions. Direct database access couples clients to compression, migration and eviction rules. Running another controller risks competing for recording and model resources.

## Decision

The app owns authorization and state. Its executable also runs as a CLI or a stdio MCP server before starting AppKit. Both clients call the same bounded, per-user Unix socket. A basic grant covers reads and file transcription. Import and recording requests each require an additional grant and a confirmation in the app. URL handling is limited to navigation.

## Consequences

The app has to be running. Same-user processes share the grants and can forward results elsewhere. There is no per-client identity or network endpoint. Turning access off blocks future responses and resets the event stream. Local storage remains private to the implementation.

## Links

- [Agent access change](../../openspec/changes/add-agent-access/design.md)
- [Setup and permissions](../agents.md)
