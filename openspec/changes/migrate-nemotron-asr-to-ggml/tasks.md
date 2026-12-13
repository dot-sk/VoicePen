# Tasks

## 1. Baseline and contracts

- [x] 1.1 Run the existing English Core ML adapter in Release on a pinned, transcribed public fixture set. Save reproducible local baseline WER, load, first and repeated inference, peak memory and switching results before removing its harness.
- [x] 1.2 Add automated native fixtures for short words, former chunk boundaries, partial tails, no speech, long recordings, unchanged input and sample counts. Test quiet evidence gain, silence and normal levels. Verify the assertions detect dropped or duplicated tails and added input.
- [x] 1.3 Add Swift Testing coverage for verified English execution, wrong digest, profile, runtime and backend failures, diagnostics privacy, preserved capabilities, cancellation, timeout, failure and retry. Verify no late insertion, duplicate history or fallback.
- [x] 1.4 Add deterministic load and lease tests with explicit checkpoints for switching during warmup or inference, returning to a pending load after cancellation, deletion while active, stale readiness and final release. Check exact load counts and captured metadata.
- [x] 1.5 Record the English backend and asset delivery decision in Docs/adr and link the affected prior decisions. Check the scope explicitly preserves meeting diarization.

## 2. Shared native recognition

- [x] 2.1 Verify the pinned isolated framework supports both profiles. Extend package checks and provenance, and run automated native load and backend-placement checks with each accepted GGUF and deliberate mismatches.
- [x] 2.2 Extract shared load tracking, leases, serialized execution and native session ownership from GigaAM. Run the lifecycle suite from 1.4 and existing GigaAM timing, confidence and cancellation tests.
- [x] 2.3 Implement the English offline profile and wire both recognizers through the same service for dictation and Meetings. Verify 1.2–1.3, the English final-only workflow, selection changes and actual history metadata.
- [x] 2.4 Replace the retired ASR adapter and streaming harness, update affected tools, test configuration and audio architecture docs. Verify English recognition builds without NemotronFileContext and existing FluidAudio speaker diarization tests still pass.
- [x] 2.5 Extend the automated coexistence probe to alternate Whisper, GigaAM and Nemotron in both loading orders. Compare each profile with standalone output and check repeated teardown and decoder isolation.

## 3. Installation and migration

- [x] 3.1 Add manifest, installer and deletion tests using staged fixtures for confirmed proxy downloads, progress, bad hosts, partial or corrupt files, incompatible markers, timeout, cancellation, insufficient space, retry and active use. Verify unrelated assets survive.
- [x] 3.2 Add upgrade tests for selected and remembered Core ML installations, decline, missing-model hotkey, interrupted commit, successful replacement, restart and compatible later updates. Assert no implicit downloads or history rewrites.
- [x] 3.3 Implement the separate GGUF revision and atomic managed installation using the existing logical model ID. Remove retired ASR-specific downloader and URL exceptions. Run 3.1–3.2 against a candidate manifest and verify only known obsolete English assets are cleaned after commit.
- [x] 3.4 Update installation and downgrade documentation. Verify a clean install and a legacy fixture both reach readiness with one confirmed replacement and no change to other preferences.

## 4. Model acceptance and GitHub delivery

- [x] 4.1 Add automated publisher tests for dry-run isolation, missing evidence, tag collision, immutability, non-latest release, tampered readback and successful promotion. Verify failures leave shipping URLs and other releases unchanged.
- [x] 4.2 Extend existing model asset tooling for the pinned English Q8_0 and reproducible notices ZIP. Document source revisions, redistribution review, sizes, digests and commands in Docs/model-assets. Verify deterministic rebuild and inspect the dry-run plan without publishing.
- [x] 4.3 Repeat 1.1 with the packaged Release backend and matching fixtures. Produce a reviewed acceptance report bound to the exact weights and runtime hashes. Verify the quality, switching and integrity criteria in design.md before publication.
- [x] 4.4 During authorized implementation, verify repository policy, target commit and free version tag. Publish only the GGUF and notices as a non-latest dot-sk/VoicePen model release. Verify both anonymously by full byte count and SHA-256 and confirm the appcast and latest app release are unchanged.
- [x] 4.5 Promote the verified GitHub URL and identity into the bundled manifest. Run the public readback check and installer tests using the promoted entry and record the release evidence in the model asset guide.

## 5. Integration checks

- [x] 5.1 Run openspec validate migrate-nemotron-asr-to-ggml --strict, make test, make build and git diff --check. Confirm the application target and test package both use the accepted runtime.
- [x] 5.2 Run the hosted native acceptance and upgrade suites against the final manifest. Confirm dictation, Meetings, diarization and model switching pass together and no private fixtures, transcripts or model binaries enter Git.

- [x] 5.3 Run GigaAMLifecycleTests and NemotronRecoveryTests with a constrained cooperative pool to verify progress during synchronous native work.

## Verification

- Docs/evaluate-nemotron-ggml.md and Docs/model-assets/nemotron-english-acceptance.json record Release acceptance. Both short regressions passed with and without trailing silence. Hosted scores were 92/96, 152/160, 242/251, 0/441 negative texts, 50/1150 word edits, 436 ms median verified reload.
- Installer tests simulate timeout and out-of-space errors after a partial staged write and verify preservation of the previous model and marker followed by successful retry. Transfer, cancellation, digest mismatch, partial resume, markers, deletion leases and interrupted replacement have automated coverage.
- The mock publisher suite checks the deterministic notices archive and refuses unaccepted, conflicting or altered artifacts.
- Immutable release 480500782 passed anonymous readback twice. See Docs/model-assets/NEMOTRON-ENGLISH.md. The promoted manifest passed 10 hosted tests including a verified local upgrade fixture, and 835 Swift tests. The hosted reload median after promotion was 450 ms. No release of the application was made.
