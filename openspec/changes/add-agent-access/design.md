## Context

The running app owns live stores, recording state, permissions and installed models. SQLite payloads may be evicted. The app executable can dispatch --cli before AppKit starts.

## Goals / Non-Goals

Support local user automation. No network listener, background recorder, remote credentials, arbitrary command execution, persistent event journal or automatic changes to agent configurations.

## Decisions

Use a private per-user Unix socket scoped by app bundle ID with bounded JSON messages, one request per connection. Same-user processes share grants. Check gates in the running app per request. CLI and stdio MCP call the same service. Poll a bounded in-memory feed for JSONL. Register navigation-only URLs. Ship instructions via explicit skill install. Return allowlisted data, never serialize stores directly.

## Risks / Trade-offs

The app must be running. Same-user tools can read authorized data until disabled. Confirmation is required for each import and recording transition. Large inputs and unsupported timestamp requests must fail explicitly. Isolate blocking I/O from the UI.

## Migration Plan

Default all grants off on upgrade. Disable access to roll back. No history schema migration.

## Integration contract

The app handles --cli before creating NSApplication. CLI and MCP share command validation. AgentService checks access for each operation and discards results from an earlier grant after revocation. A request has an operation and named string arguments. Responses carry version 1 and either a JSON result or a stable error code.

History returns source URLs, dates and status with no content in lists. Search and detail read compressed meeting bodies off the main actor. A full decompression buffer is retried to avoid silently returning prefixes. Event cursors expire after revocation, restart or falling behind the in-memory feed.

Dictionary preview uses a snapshot, and confirmation applies only that preview. Recording requests go through the existing meeting lifecycle. File transcription decodes the first audio track in short windows and uses the selected local model. See [the command reference](../../../Docs/agents.md) for user-facing examples.
