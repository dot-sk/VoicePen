# Design

## Context

The Nemotron completion marker includes its runtime package identity. Changing the native library version alone would invalidate compatible immutable weights. FluidAudio 0.18.7 retains the local loading APIs and legacy encoder but gates diarization behind the `Diarizer` trait.

## Decisions

- Enable only `Diarizer` in dependency traits, retaining ASR and excluding TTS and the optional Rust normalization engine.
- Keep existing immutable model revisions and CPU plus Neural Engine ASR configuration. Continue calling local `loadModels(from:)` rather than upstream download helpers.
- Update the manifest and recognizer runtime identity to 0.18.7. Accept the exact 0.17.7 predecessor marker only when model ID, revision, artifacts and installed file sizes still match. Leave markers untouched to allow rollback.
- Preserve the current offline diarization configuration, cancellation boundaries and file-recognition tail flush.

## Risks

Native runtime changes require inference and performance comparison on the same fixtures before publication. Older encoders remain supported, but this upgrade alone does not install the new encoder-v2 or claim its Neural Engine speed improvement.
