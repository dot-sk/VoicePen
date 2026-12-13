---
id: ADR-0016
status: accepted
date: 2026-12-13
---

# Run Nemotron English through the existing native ASR runtime

## Context

English Core ML ASR repeatedly spent 22–23 seconds loading its models in the M1 Max experiment. The pinned transcribe.cpp binary already runs the matching English FastConformer RNN-T GGUF on Metal. Alternating it with GigaAM showed 29–60 ms Nemotron reloads with warm caches. The single-clip probe establishes feasibility. Release corpus acceptance and public asset readback remain required before distribution.

## Decision

Use one shared native ASR service for GigaAM and Nemotron, with explicit model profiles and fresh sessions. Preserve existing public English capabilities and logical model identity. Replace the English Core ML adapter and its fixed trailing-silence workaround with complete offline input. Preserve the existing separate FluidAudio speaker diarization service.

Use the pinned Nemotron Q8_0 GGUF and distribute it with NVIDIA model terms, conversion provenance and runtime notices through a versioned VoicePen GitHub model release. Installation verifies size and SHA-256. Keep a null URL in the bundled candidate until both public assets have been read back and verified. Existing users confirm a replacement download. Legacy managed ASR files are cleaned only after installation commits.

## Consequences

The shared lifecycle must preserve in-flight requests and distinct profile capabilities. One native framework avoids duplicate GGML registrations. English weights grow to about 730 MB. A downgraded application may need to download the earlier Core ML assets again. No automatic language routing or streaming UI is introduced.

This supersedes [English Core ML ASR](2026-10-23-nemotron-english-file-asr.md) and its adapter-specific finalization strategy for English recognition. [Meeting speaker diarization](2026-10-22-nemotron-offline-diarization.md) retains its existing backend.

## Short-input recovery

The full-input greedy port lost isolated commands that Core ML recognized. Changing precision, CPU placement, trained lookahead, STFT boundaries and initial feature cache did not close the gap. A diagnostic beam implementation also fell short. Keep the existing accepted native binary and decoder.

After an empty English result on at most five seconds of prepared input, permit one fresh-session retry with 300 ms of leading acoustic context when the original audio has three consecutive Silero frames above the high-confidence threshold. This matches the boundary context retained by existing audio preprocessing. The ordinary dictation speech gate remains unchanged. Guard failure or unavailable detection preserves empty output. Never retry a nonempty result, another recognizer or a failed operation. Cancellation checkpoints cover speech detection and both attempts.

The strong guard rejected all 20 new noise texts introduced by an unguarded retry on 120 one-second ESC-50 prefixes. The synthetic and complete ESC controls stayed empty. A quiet input with peak in (0.0001, 0.1) gets 5× gain only for the high-confidence Silero check. This restored two quiet commands without an additional substitution on conditioned input. Raw isolated-command counts are 92/96 and 152/160 versus Core ML 92/96 and 150/160. On conditioned commands the new adapter produced 242 correct and three wrong versus 241 correct and two wrong previously. Source WAV, recording duration and original sample count remain unchanged. No token or word-specific rescue rule is introduced.

The retry retains one loaded model and its lease. It allocates a bounded additional PCM array of at most 84800 Float32 samples, about 332 KiB, and uses a fresh session after the first session is released. Native stage timings include both attempts while diagnostics keep the original input sample count. This avoids holding both inference graphs or loading another ASR engine.
