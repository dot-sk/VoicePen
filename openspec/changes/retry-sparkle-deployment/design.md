## Decisions

Use the Pages deployment API with the existing artifact ID and the runner identity. Accept only the current repository's tagged release workflow for the newest published app version, on a manual run from main. Do not download or execute code from the release artifact.

## Risks

The retained artifact expires. Stop on a missing or ambiguous artifact. Recheck the live feed after deployment.
