## Why

VoicePen can turn a spoken technical term into a plausible but unrelated word. An agent reading a fluent transcript can carry that mistake into a decision or a code change.

## What Changes

- Warn about recognition errors when returning transcript text or excerpts through CLI and MCP.
- Teach the shared skill to infer likely technical terms from context and verify consequential ambiguity.
- Keep ordinary dictation, stored text, source links and timestamps intact.

## Capabilities

### New Capabilities
- `agent-access` — extend the pending local agent capability from `add-agent-access` and `install-agent-tools`.

### Modified Capabilities

None.

## Impact

Agent-facing output, tool descriptions, the installed skill, documentation and tests. No new access, storage changes or client-specific setup.
