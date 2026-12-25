# Design

## Context

The picker initially reads Core Audio before permission is granted. The app normally gets device notifications, but a change across authorization or suspension can be missed. A regression test reproduces the stale picker while the existing shared capture resolver returns the new microphone.

## Goals / Non-Goals

Keep the picker, microphone capture and no-speech feedback consistent. Preserve manual device identity, active recordings, the detector, archive policy and text insertion rules. Do not select devices by enumeration order, model name or the separate Voice Control preference.

## Decisions

- Keep Core Audio notifications and refresh the existing device list at lifecycle and settings boundaries. The shared capture path already resolves the selection for each preparation. No polling, second resolver or extra recording retries.
- Carry the captured display name only with the current recording. For a no-speech decision, use the existing non-activating overlay and hide scheduling. Avoid reporting a device fault when speech detection alone cannot establish one.

## Risks / Trade-offs

Compare incoming notifications with the last displayed snapshot, including explicit refreshes. An independent observer cache could drop a switch back to the original input. Never substitute another microphone for an unavailable explicit choice.
