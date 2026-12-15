# Design

## Context

The earlier native evaluation and Debug experiment established the working path. This change supersedes their opt-in and staging restrictions and keeps the accepted HUD design.

## Goals / Non-Goals

Reuse the existing GigaAM v4 Q8_0 and microphone stream. No new model, second recognition pass on success, or changes to release evidence.

## Decisions

Maintain the streaming implementation in the pinned native patch series. Default to fixed 320 ms without trace I/O. Only a separate probe build enables diagnostic context selection. Rebuild and compare two clean packages before advancing binary and manifest pins. Preserve the compatible API and verify the other native profile.

Remove the launch gate. Request live preview with each eligible stream. Cold, incompatible or incomplete attempts continue through the existing full-recording route. Hide drafts on release and preserve speech detection, normalization, cancellation and single insertion. Do not select GigaAM for users of other engines.

## Risks / Trade-offs

Drafts are visible during screen sharing. Streaming and batch text may differ. The user accepted default behavior, while historical quality evidence and any remaining release checks retain their original scope. Roll back the native package, manifests and app changes together if needed.
