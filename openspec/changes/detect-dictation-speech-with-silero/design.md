# Design

## Context

Docs/evaluate-no-speech.md measures substantial loss of short commands with default segments. The microphone flow requires silence analysis on the same conditioned signal as ASR.

## Goals / Non-Goals

Suppress empty dictation locally. Leave RNNoise, archives, Meetings, decoder options and the minimum recording duration unchanged.

## Decisions

Inject a dictation-only scorer into existing detached preprocessing. Reuse the packaged whisper CPU VAD and serialize access to its mutable state. Read frame scores only after successful inference. Keep RMS for boundaries and as the sole decision if unavailable. Reject digital silence directly. Do not require both RMS and Silero for valid speech.

## Risks / Trade-offs

Score thresholds can lose quiet speech. Before activation replay the production Dictation directory, checking linked insert attempts and short examples separately. Require at most 0.1% lost on linked, previously accepted recordings. Unlinked recordings have unknown labels. The historical replay cannot reproduce live denoising exactly. Disable by removing scorer injection.
