## Context

The 320 ms stream can omit speech. Increasing context also introduced omissions and another decoder requires new weights.

## Goals / Non-Goals

Recover high-agreement interior insertions locally. Leave partial output, endpoints and existing text intact.

## Decisions

Keep capped in-memory audio from the actual dictation stream. Use existing token timing and local Silero scores to select a small number of gaps. Retry on the same loaded model under the native gate. Require distinct narrow and wide windows with unchanged neighboring words. Stop after one confirmed insertion. Preserve the final stream diagnostics and remap existing confidence.

## Risks / Trade-offs

Correlated errors remain possible. Reject ambiguous anchors and repeated guesses. Limit the audio and number of checks to bound release latency. Skip recovery on detector or retry failure and propagate user cancellation.
