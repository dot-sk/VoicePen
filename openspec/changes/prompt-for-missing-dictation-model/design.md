## Decisions

Use the existing foreground AppKit confirmation and model download path at the missing-model guard. A transient overlay could disappear while the user is speaking. A persistent confirmation stays visible across key release and provides a direct remedy without notification permission. Guard nested modal event delivery and recheck selection before starting the download.

## Scope

Keep other readiness states, Meeting recording and the Settings download control unchanged.
