## Context

The CLI and MCP share command definitions and a versioned JSON envelope. The installed skill also works as a standalone guide. Ordinary paste and history storage have independent plain-text contracts.

## Goals / Non-Goals

Deliver a short, consistent cue even without the skill. Keep interpretation with the agent. Avoid automatic word substitutions, confidence estimates and changes to the insertion pipeline.

## Decisions

- Add guidance at the client output boundary. An optional envelope field keeps existing result readers and the local transport compatible. Put the cue ahead of the Markdown body so it stays separate from a quotation.
- Reuse the guidance in agent discovery and the skill. Give the skill general advice on sound-alike terms across languages. Keep concrete examples in documentation so they cannot bias the interpretation of unrelated requests.

## Risks / Trade-offs

Clients that extract only raw text can miss the cue. Reinforce it during discovery and document the field. Leave user-installed files intact under the existing installation rules.
