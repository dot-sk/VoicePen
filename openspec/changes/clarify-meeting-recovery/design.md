## Context

The download task includes unrelated cleanup after verification. Waiting for the whole task allows other activity to interrupt the transition. Old history errors can contain absolute file paths.

## Goals / Non-Goals

Preserve explicit consent and the existing recording deadline. Keep real transcripts available and avoid guessing failure causes from saved messages.

## Decisions

Consume a scoped request on the main actor during installation completion before optional background work. Recheck the selected model, entry, availability and busy state. Render recovery from current facts and keep saved diagnostics out of the empty transcript UI. Forward real transfer fractions only.

## Risks / Trade-offs

Unknown transfer length and local model preparation have no reliable percentage. Use indeterminate progress in these phases.
