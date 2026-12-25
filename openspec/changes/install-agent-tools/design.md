## Context

The app already dispatches `--cli` before AppKit launch. Its executable and bundle ID identify the matching service. The existing skill installer writes a bundled SKILL.md and preserves user edits. Settings and the command palette share search terms.

## Goals / Non-Goals

Allow setup without the checkout, network, administrator rights or assistant-specific choices. Keep the existing access gates, confirmation flow and local protocol. Do not register MCP servers, run the user’s shell on startup or install tools when Settings appears.

## Decisions

- Add two inline actions in the existing Agent Access group, with selectable paths and independent feedback. Explain `voicepen --help` and `voicepen mcp` over stdio. Keep the privacy boundary visible and retain the shared settings bindings.
- Publish a small, executable launcher under `~/.local/bin`. A direct symlink to the GUI executable would lose the required `--cli` switch. Quote the current bundle executable as a literal and forward arguments unchanged. Preserve existing files and show conflicts instead of changing them.
- Use one shared skill destination. An existing user-managed `~/.agents/skills` directory link is legitimate. Reject links at the individual skill directory or file. Keep old explicit CLI forms usable for existing scripts. No client name in the normal flow.
- Perform filesystem work off the main actor. Treat installed state as a filesystem fact, never a saved grant. A GUI process can have a different PATH from Terminal. If its PATH lacks the directory, offer a copyable shell command conditional on the terminal actually needing it. Leave shell startup files alone, including managed dotfiles.

## Risks / Trade-offs

Moving the app can invalidate an absolute launcher. Report a conflicting or stale launcher and let the user review it. A GUI client can also use the absolute path. Removing the installed files rolls back setup without affecting grants.
