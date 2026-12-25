## Context

MeetingPipeline.stopAndProcess currently stops capture before mastering and preparing ASR. A missing model can reach saveFailedEntry, which retains recovery audio but presents a generic failure. MeetingRecordingStore already handles consent, source warnings, cancellation and processing deadlines. Meeting history and the optional saved-recordings archive have different lifetimes.

The GigaAM v4 320 ms runtime ships with dictation. Its Swift stream currently finishes with includeTimestamps false. Meeting defaults include timecodes and voice leveling. MeetingAudioChunker builds a continuous microphone/system timeline and whole-file leveling can depend on future samples. Feeding raw microphone packets to DictationStream would lose remote participants and break that contract.

## Goals / Non-Goals

Ship the missing-model experience independently first. Then reduce Stop-to-readable-transcript latency for ready GigaAM v4, including default settings. Keep the final local transcript, recovery and speaker workflows. Exclude live text UI, streaming other recognizers, cloud services and changes to recording permissions or retention periods.

## Decisions

### 1. Separate recording safety from transcription readiness

Use the shared installation status for the effective recognizer. An installed model that is loading is distinct from missing weights, a backend failure and an optional speaker model. Keep the recording controls usable. The persistent recording panel and Meetings view show a nonblocking warning alongside any capture warning. Illustrative English copy follows the current app UI.

- During capture show “Recording · GigaAM v4 is needed for transcription. You can download it after the meeting.”
- On Stop show saving progress until the recovery manifest, readable files and history entry are confirmed. Then surface “Recording saved · Transcript waiting for GigaAM v4. Available for transcription until {local date and time}.” Provide “Download & Transcribe” and “Later”. A menu-started meeting must also surface this result with a way to open the specific entry.
- On return show the same status in the row and detail with the real deadline. If weights are ready, offer “Transcribe”. Never use the archive toggle as evidence of recoverability.

Use a typed optional pending reason with model identity on the existing recoverable meeting entry, preserving decoding of old rows and the existing status representation for older clients. Resolve the visible state before generic failure copy, including filtering and accessibility. For older failures with valid audio, always expose audio availability and offer the appropriate retry based on current readiness. Never guess historical failure causes by matching localized text.

Keep the existing seven-day recovery period for untranscribed audio, measured from Stop. Validate actual availability on open and before retry. Failed retry or download never extends it. Successful processing uses the existing 24-hour policy. If persistence fails, keep surviving source files available for a save retry, explain the failure and avoid promising recovery. Preserve no-speech handling once speech analysis is conclusive.

### 2. Scope consent to a single saved meeting

MeetingRecordingStore owns an explicit continuation keyed by entry, requested model and attempt. Reuse shared model download, confirmation, progress, proxy, verification and cancellation. Recheck availability at Stop. If installed by then, process the entire meeting even if recognition could not start at the beginning. Waiting for weights releases processing state and has no ASR timeout.

Only the entry action authorizes starting its retry after verified installation. Join an existing install when appropriate. Revalidate the entry, audio, selection and attempt before invoking the existing retry pipeline. If busy, show ready-to-transcribe when available. Deferral, cancellation, deletion, expiry, a selection change or relaunch invalidate the continuation. A settings download never starts a backlog. Allow explicit retry with another selected compatible model. Preserve the same entry ID and any existing usable text.

### 3. Treat online work as a recoverable optimization

Keep capture writers authoritative. A meeting-owned coordinator consumes bounded copies of time-aligned samples off capture callbacks. Use the same input processing, active-time clock, format, gap handling and source flags as file mastering. Buffer until both source watermarks allow committing a mixed interval. Represent verified source silence on the timeline and reject uncertain gaps or buffer overflow. Do not retain meeting-length PCM in memory.

Use one meeting request with a shared model lease and serialized inference. Keep decoder state across uninterrupted speech, refreshing it only during sustained quiet. Release the execution slot between bounded work units so push-to-talk can proceed. If the backend cannot yield, abandon speculative work for the meeting. Capture must continue independently. Keep provisional tokens private and retain aligned positions for the final timeline. Do not split speech at fixed times.

Before rollout, compare an incremental mixer and stateful leveling against the complete master. Define a validated processing profile for the default settings, including a consistent gain across blocks, chronological source mixing, real timing and tail handling. Whole-file effects cannot simply be run on independent windows. If the profile cannot preserve the required behavior, keep the full-recording path and report the blocker. Disabling default timecodes or leveling to pass the benchmark is out of scope.

### 4. Finalize once

Snapshot the speculative model, language, dictionary and effective processing options. At manual or automatic Stop drain capture writers, freeze the final timeline and compare the processing snapshot with the selected configuration. The single authoritative whole-meeting recognition request may reuse compatible streaming state. Flush the tail once, apply normalization once and perform requested speaker analysis against the final timeline. Preserve supported timestamps, source flags, metadata and cancellation. Keep recording, finalization and labeling progress distinct.

On incompatible settings, missing coverage, untrustworthy requested alignment, slow inference or stream failure, discard speculation and use the existing complete-master path from the start. Only one attempt can commit a result. Cancellation invalidates late callbacks and follows separate capture and processing cancellation policies. Never run a second full ASR pass on a successful fast path.

## Risks / Trade-offs

- Busy hardware and long meetings → replay short, 30-minute and maximum-length dual-source fixtures in real time. Trace capture drops, queue high-water mark, memory, Stop-to-text and Stop-to-final-entry separately, including speaker labeling.
- Quality regressions → pair identical recordings with current batch results. Check first and last words, source overlap, silence, timing drift, speaker attribution and annotated word error. Keep private recordings and transcripts local. Use synthetic markers for automated coverage.
- Misleading speedups → proposed release target on the same supported Mac with warm GigaAM and default options is median Stop-to-readable-text under five seconds and at least twice as fast as batch on 30-minute fixtures. Report fallback rate, p95 and hardware. Include fallback attempts in end-to-end figures. This is a target pending measurement.

## Migration Plan

Deliver the pending-state UI and continuation first with batch processing. Validate the meeting stream offline and in the real capture pipeline before enabling it by default. Keep the coordinator removable without changing stored audio or retry semantics. When syncing specs, scope existing whole-file mastering and leveling scenarios to the batch route and retain the one-request invariant for the continuous route.

## Streaming gain decision

The late-peak replay rules out a global gain chosen after capture for a decoder already consuming samples. Use one persistent envelope per 16 kHz source with the existing gain bounds, fixed analysis cadence independent of callback size and gradual attack and release. Follow the mix with optional continuous dynamics and a soft peak ceiling. Silence cannot increase gain. This path has no lookahead or drain padding. Compare speech, timing, clipping and coverage with the system-rendered reference. Identical audio across packetizations is required, identical PCM to noncausal batch processing is not. Keep system effects on the original batch and retry route.

See [paired controls and replay measurements](leveling.md).

## Pause and speaker corrections

The mixed-language control loses English after Russian even when channels are reversed. Retain one meeting request and refresh native decoder state only in sustained silence after activity. Preserve every frame once, translate native positions by the cumulative sample offset, and propagate cancellation or failure to the existing fallback. The ordinary batch and dictation paths stay unchanged. Resolve weak word assignments locally so one ambiguous word cannot collapse unrelated speaker groups.
