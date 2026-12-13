# Design

## Context

The isolated VoicePenGigaAM framework pins a patched transcribe.cpp, a 600M GGUF and CTC-specific evidence. Its stock25 output and confidence calibration describe that model only. The current Swift adapter benchmark includes file I/O. See Docs/gigaam-integration.md.

## Goals / Non-Goals

Keep one native GigaAM backend and measure v4 before replacing its implementation. Use full-context offline inference with bounded long-input processing. Leave audio capture, RNNoise, VAD settings, Whisper, Nemotron and diarization models alone. Defer streaming and raw-head inference.

## Decisions

- Start from transcribe.cpp 1690f28829bb5690de013b5b9b9d1c387b373209 and ai-sage/GigaAM-v4 180301a192bb45bc2b2ca122e0d4aab24ffe7a96. Convert E2E locally. Preserve framework symbol/resource isolation and validate the session API against the pinned headers. Compare the upstream mirror byte for byte with the local conversion. Use the separately authorized VoicePen GitHub release for client downloads so installation works where Hugging Face is blocked.
- Compare F16 and Q8_0 independently against official E2E output and human references. Use the same audio, normalization, hardware and repeat policy as the 600M baseline. See research/README.md. Prefer Q8_0 if it preserves F16 quality and warm latency within repeat variation. Otherwise use validated F16. Block rollout on unexplained regressions in base or alias WER/CER, mixed-language terms, latency or completeness. Review formatting separately since normalized scores discard punctuation.
- Map RNN-T pieces to rendered words and original sample offsets before dictionary edits. Verify actual probability semantics before exposing hints. Keep the existing missing-evidence fallback and require a reviewed v4 policy before shipping confidence. A token position alone cannot establish confidence.
- Preserve the shared model lifecycle. Remove the 600M manifest entry, build and distribution paths, private patches and CTC-specific adapter logic. Keep only the migration identifier and historical data readers. Use a distinct verified artifact identity. Rewrite legacy active and remembered selections before unknown-model recovery via shared settings, including compatible language preferences if present. Reconcile the parallel language-aware-model-selection delta's CTC wording when syncing. Preserve historical identities.

## Risks / Trade-offs

- A fast CLI run can conceal truncation, fallback or adapter overhead. Require graph evidence, boundary tests, same-process Whisper coexistence and paired Swift measurements before release.
- The narrower language set and new download interrupt existing users. Surface supported languages and missing weights. Retire managed legacy files after verified v4 installation, even when a different model is selected. Retry safe cleanup after restart. Never follow symlinks or recursively delete unrecognized contents.
- Record the backend/profile change in a successor to the native 600M ADR at implementation.

## Migration Plan

The v1 model-only publication used the existing repository settings with immutable releases disabled. Both assets passed anonymous download, size, digest and byte comparisons. Pin the verified GitHub URL and model identity in the app. Preserve the stricter publication workflow for future releases. The prior 600M release assets were removed. Rolling back requires a compatible previous app and an independently retained copy of the old weights.

Integration closure is separate from application distribution. Retain the human-reference, macOS 15 and confidence calibration checks in Docs/gigaam-integration.md.
