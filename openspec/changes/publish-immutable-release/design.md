## Context

Published release assets are immutable. GitHub only accepts new assets on a draft.

## Decisions

Prepare the signed appcast before creating the draft. Use the runner's GitHub CLI to create a draft for the verified tag with its archive attached, then publish the draft as a prerelease. Failures before publication must stop Pages deployment.

## Risks

A failed upload can leave an unpublished draft. Inspect its assets before retrying. Never replace a published tag.
