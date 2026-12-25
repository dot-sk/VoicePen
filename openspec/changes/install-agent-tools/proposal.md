## Why

Agent Access explains permissions but leaves people to find a shell script in the checkout and choose an assistant before installing instructions. A download of VoicePen should be enough to set up a terminal or a local agent.

## What Changes

- Expose the local CLI and stdio MCP interface in Settings alongside the existing grants.
- Offer independent actions for installing the current app’s `voicepen` command and a single shared skill, with safe feedback on conflicts.
- Support `voicepen skill install` without a client name and keep existing invocations compatible.

## Capabilities

### New Capabilities
- `agent-access` — add local tool installation requirements alongside the pending `add-agent-access` change.

### Modified Capabilities

None.

## Impact

Settings, settings search, the CLI, user-owned setup files, tests and documentation. No new dependencies or changes to the agent transport, database or permission defaults.
