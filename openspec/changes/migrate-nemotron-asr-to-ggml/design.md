# Design

## Context

The current English path uses FluidAudio's streaming manager after capture and submits a synthetic 2.24 s tail. The app already embeds one isolated transcribe.cpp binary for GigaAM v4. A local probe loaded the English Q8_0 through that exact framework on Metal. On a 3.776 s English clip it returned consistent nonempty text in about 42 ms warm. The first observed load took 5.46 s. Core ML's first observed load included ANE compilation. Debug Swift versus optimized native timings and one clip establish feasibility only.

## Goals / Non-Goals

Keep one native implementation of model ownership and inference for the two transcribe.cpp recognizers, with explicit model-specific behavior. Preserve current public backend identities, English-only greedy decoding and final-only output. Leave capture, silence trimming, postprocessing, language selection, Whisper and Nemotron-3 offline speaker diarization alone. No permanent multi-model cache or streaming UI.

## Decisions

### Share mechanisms, isolate profiles

Keep RoutingTranscriptionClient and PreparedTranscription as the app boundary. Wire one shared transcribe.cpp service for both backend slots and deduplicate resource-release calls. Keep AppController responsible for composition only. Extract the proven GigaAM load tracking, cancellation, leases and execution gate into that service. Use a key containing model ID, revision, digest and compatible package identity. Reactivating a pending load clears its inactive status. Hold leases through native completion even when the Swift waiter has timed out. Create and free a fresh native session for each request. Preserve readiness tracking across warmup, dictation and Meetings.

Keep the C ABI, handle lifetimes, PCM validation, cancellation callback and error translation behind one native adapter. Use small explicit profiles for model validation, input policy, run options and result mapping. Retain GigaAM's bilingual windows, token timing and confidence logic in its profile. Nemotron validates the English streaming model variant against the accepted package and uses offline transcribe_run over prepared 16 kHz mono PCM with timestamps disabled. Verify backend placement and language support against actual runtime metadata. Do not copy GigaAM-specific architecture checks, limits or synthetic streaming padding. Check native long-input behavior before cutover. Block release on truncation or unsupported previously valid lengths.

Keep the existing isolated binary name for ABI stability. Extend package provenance and verification to cover both profiles. Rebuild reproducibly from pinned sources only if needed. Avoid a second GGML binary, duplicated Metal registrations and a hierarchy of per-engine managers. Retain a separate Whisper client. Record the backend and distribution decision in an ADR superseding the English Core ML decision and its obsolete tail workaround during implementation.

### Remove the retired path

Retire NemotronFileContext, the English Core ML context loader, multi-file ASR downloader, ASR-specific Hugging Face allowlist, legacy readiness exceptions and old streaming harness. Replace their tests with equivalent native and migration coverage. Audit build flags, fixtures, CI, docs and optional local tools including Tools/TinyLID/Switch.swift if present. Keep the ability to identify managed legacy assets for migration. Leave NemotronOfflineContext, its package, downloads and diarization checks intact. Keeping a hidden Core ML fallback would retain both lifecycle and distribution costs.

### Installation identity and distribution

Keep logical ID `nemotron-speech-english-0.6b` and backend `nemotron`. Give the GGUF a distinct revision, runtime binding and managed installation location. Reuse shared single-file download and verification code with a narrow release allowlist per profile. Stage alongside the destination on the same volume. Commit verified weights and marker together, recover idempotently after interruption and clean only known owned legacy files after commit. Never recursively delete an unrecognized directory. Retain existing confirmed missing-model behavior, including the active prompt-for-missing-dictation-model change.

Candidate inputs for verification:

- transcribe.cpp `1690f28829bb5690de013b5b9b9d1c387b373209` with the existing VoicePen patches. Verify the actual packaged binary and patches before acceptance.
- [English GGUF Q8_0](https://huggingface.co/handy-computer/nemotron-speech-streaming-en-0.6b-gguf/tree/7df420cc3fb915a3b334560dac712af44fc41ef5), 729650176 bytes, SHA-256 `90d8c89714cd31efc88be62a40c6b2bea57e0cc2063af1ffe2c28f1a228ca110`. Preserve the original NVIDIA checkpoint and conversion provenance. Verify redistribution terms and notices before publishing.
- Proposed fresh non-latest release under `dot-sk/VoicePen` at `model-assets-nemotron-speech-streaming-en-0-6b-q8-0-v1` with `nemotron-speech-streaming-en-0.6b-Q8_0.gguf` and a matching `-notices.zip`. Check availability before use. Never replace an occupied tag. Follow the standard GigaAM publication checks in Docs/model-assets/GIGAAM-V4.md, including release immutability and reviewed acceptance. Its earlier exception does not carry over. Enable release immutability after quality acceptance under the explicit repository-owner authorization.

## Risks / Trade-offs

- Offline decoding can change short words, punctuation and final tokens. Capture baseline evidence before removing the old harness. Compare Release builds on the same public English fixtures with references. Validate WER, tail and silence regressions, long inputs, first and repeated loads, first inference, warm p50/p95, peak memory and alternating backends. Record fixture identities, hardware and cache conditions. Require working fixtures, no WER regression on the fixed reference set and lower repeated-load median over matching runs before promotion. Keep private recordings and their outputs local.
- Shared execution could leak options or break cancellation. Exercise both load orders and repeated transitions with Whisper and GigaAM. Keep native integration separate from deterministic Swift Testing doubles.
- GGUF is larger and staging needs temporary disk space. Insufficient space must leave existing files intact and allow retry.

## Migration Plan

1. Capture the old baseline, add contract tests and validate the new profile with isolated local assets. Keep the candidate manifest outside the shipping app until readback.
2. Prepare deterministic GitHub assets and acceptance evidence. Dry-run with no network writes. Publish only in a separately authorized implementation step. Read back both assets anonymously, verify hashes and then promote the exact URL and identity.
3. On upgrade retain the logical selection and require one confirmed download. A verified replacement may retire the previous managed ASR files. Restart must not trigger another download.
4. On failed acceptance or readback, keep the shipping manifest unchanged. Roll back a shipped regression by reverting app code and manifest together. A downgraded app may require a confirmed reinstall of the old weights. Preserve published releases, other models and history.

## Empty short-input recovery

The full-input port regressed on short isolated words despite improved LibriSpeech WER. F16 weights, CPU execution, the trained streaming lookahead menu, reflect STFT padding and reference-style initial mel-cache did not close the gap. A diagnostic beam implementation also fell short. These alternatives remain experiments and do not enter the packaged runtime.

Keep the first complete offline greedy attempt unchanged. For an empty result on at most five seconds of prepared English PCM, require three consecutive Silero frames at probability at least 0.9 on the original timeline before one fresh-session retry. For signals peaking below −20 dBFS, apply 5× gain only to the detector copy, leaving near silence and the ASR input unchanged. Each score covers 32 ms, giving 96 ms of sustained high confidence. Prefix only the recovery input with 300 ms of silence, matching VoicePen's existing boundary context duration. Preserve source files, effective sample counts, selected profile and final-only result delivery. Do not retry nonempty output, long input, uncertain detector results, errors or another recognizer. Cancel before and after the speech check and recovery. Sum native stage timings while retaining original input count.

A plain retry created words on 20 of 120 one-second ESC-50 prefixes. The sustained-confidence condition rejected all 20 and retained the known short regressions. Before adding quiet evidence gain, on the fixed 96-command set it produced 91 correct, 5 empty and zero wrong versus Core ML 92/3/1. One quiet recovered yes has peak 0.388 and is already rejected by the unchanged dictation gate. With that same existing gate applied to both candidates, Core ML and the recovery profile each retained 90 correct, with one and zero wrong respectively. On the independent 160-command set raw counts were 150/8/2 for Core ML and 151/8/1 for recovery, and common-gate counts were 149/9/2 and 150/9/1. These measured trade-offs favour conservative empty output over new noise text. The 73 connected-speech results are unchanged because their first results are nonempty.

Bounded gain on the detector copy improved the two raw sets to 92 and 152 correct. On conditioned input the final counts were 242 correct, 6 empty and 3 wrong. See Docs/evaluate-nemotron-ggml.md for limitations.
