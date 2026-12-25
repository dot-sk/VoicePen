## 1. Recording and recovery UX for all local recognizers

- [x] 1.1 Add MeetingRecordingStoreTests for both start surfaces, missing weights, consent and source warning coexistence, model installed before Stop, warmup and optional diarizer failures. Assert recording starts independently and download counts stay zero.
- [x] 1.2 Add MeetingPipelineTests and MeetingHistoryStoreTests for manual and automatic Stop without weights, archive on/off, failed retention or history write, relaunch, legacy entries, expiry and missing files. Assert actual readability, one stable ID, original deadline and no false saved status.
- [x] 1.3 Add store tests for confirmed, repeated, joined, declined, cancelled, failed and verified downloads. Exercise two entries, unrelated installation, selection change, deletion, expiry, busy processing and restart. Assert retry counts, model identity and recovery lifetime.
- [x] 1.4 Implement typed pending metadata and safe recovery persistence before cleanup. Pass 1.2 and existing cancellation, partial, no-speech and retry tests.
- [x] 1.5 Wire readiness and the scoped continuation through MeetingRecordingStore and the shared downloader. Pass 1.1 and 1.3 with deterministic checkpoints.
- [x] 1.6 Connect the panel, post-stop notice, list and detail actions. Add hosted coverage that starts from the menu, reaches the saved entry, defers and resumes processing without creating another entry. Verify accessible actions and language without exact copy assertions.
- [x] 1.7 Run make test and make build. Confirm a fresh install can record, stop, relaunch and transcribe a retained meeting with the batch path before enabling streaming.

## 2. Incremental meeting recognition

- [x] 2.1 Add deterministic replay tests proving recognition advances before Stop, including overlap, gaps, one missing source, uneven packet delivery, leveling and denoising. Assert ordered sample coverage and bounded buffered audio.
- [x] 2.2 Add pipeline tests for manual and automatic Stop, tail flush, no speech, normalization, real timing, speaker labels, source flags, metadata and recovery. Assert one finalization, no second ASR pass, no provisional history or insertion.
- [x] 2.3 Add failure and concurrency tests for cold or unsupported models, option changes, stream errors, overflow, alignment loss, concurrent dictation, cancellation in both phases, timeout and late completion. Assert independent capture and complete fallback or recovery as applicable.
- [ ] 2.4 Extend the local GigaAM stream for long sessions and aligned token positions. Replay public fixtures through the native runtime and verify monotonic positions, bounded inference work and timely cancellation.
- [x] 2.5 Implement the meeting-owned incremental mixer and processing profile. Pass 2.1 and compare its output with the complete master using synthetic dual-source markers across block boundaries.
- [x] 2.6 Integrate session ownership, shared inference scheduling, snapshot validation, finalization and fallback. Pass 2.2 and 2.3 with default settings and with speaker labeling.
- [ ] 2.7 Record paired batch and streaming performance and quality results per design.md, including 30-minute and maximum-length replays. Verify the proposed speed goal, no capture drops, retained start/end markers and no missing source. Report quality or timing regressions before enabling the fast path.
- [x] 2.8 Run openspec validate transcribe-meetings-during-capture --strict, make test and make build. Verify normal startup enables eligible GigaAM meetings and preserves other recognizers and push-to-talk.

## Implementation notes

- Recovery and continuation run in the normal batch path. Controller and store tests cover both entry points, automatic Stop, consent, deferral, cancellation, model changes and unrelated installations. The hosted menu test passed with fresh isolated storage and a second controller after deferral. It uses synthetic audio and injected services.
- [Replay results](replay.md) separate public decoder controls from the [paired gain and pipeline checks](leveling.md). The runtime serializes native operations per packet. Growing token history still incurs detokenization work, so a strict bound on total work per packet is unproven.

- [Measured Stop latency](leveling.md) includes paired 30-minute pipeline runs and a 120-minute worker replay. Task 2.7 remains open for real-time hardware, annotated quality and repeated latency trials.

## 3. Continuous gain validation

- [x] 3.1 Test causal prefix and packet invariance, overlap, silence, gain transitions, invalid input and the voice leveling toggle.
- [x] 3.2 Implement per-source balancing and optional streaming dynamics with peak protection. Compare with complete-file mastering on paired public fixtures.

## 4. Recognition and attribution regressions

- [x] 4.1 Verify pause-driven context renewal, absolute word offsets, continuous speech, cancellation and input accounting. Repeat RU/EN, reversed and RU/RU controls.
- [x] 4.2 Cover weak boundary words, unassigned endings and independent strong speaker groups. Replay both RTTM controls and the staggered test.
