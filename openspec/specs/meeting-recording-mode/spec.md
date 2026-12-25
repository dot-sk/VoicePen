# Meeting Recording Mode Specification

## Purpose

VoicePen needs a meeting workflow that records longer conversations with both
the user's microphone input and system output audio from other apps. This must
stay distinct from push-to-talk dictation because meeting output is sensitive,
should not auto-paste into the active app, and must not flow through hosted LLM
providers.

## Scope

VoicePen provides Meeting Mode as an explicit menu and in-app action. Before the
first meeting recording, VoicePen shows a consent reminder. Recording starts
only when Microphone permission is available and system output audio capture can
start. Meeting Mode v1 uses audio-only capture backends and shall not create a
screen capture stream.

During recording, VoicePen shows a persistent status panel with elapsed active
time, the meeting recording limit in minutes, microphone status, system audio
status, and a non-intrusive red recording pulse. The Meetings header changes its
start action to stop while recording, shows a pulsing recording icon in the stop
action, and shows a compact cancel action. Cancel deletes temporary audio and
creates no history entry. Eligible GigaAM meetings transcribe locally during capture.
Stop finalizes the transcript or runs complete-recording recognition. If the
recognizer is missing, VoicePen retains the audio for seven days from Stop
and saves a pending entry once persistence is verified. Successful processing deletes temporary audio immediately but
keeps a local recovery audio copy for retry for 24 hours. Failed or partial
processing deletes temporary audio but keeps a local recovery audio copy for
retry for 7 days. While stopped meeting audio is processing, the
persistent status panel shows that transcript processing is underway instead of
showing microphone and system audio as unavailable.

Meeting history is separate from dictation history. It stores transcript text,
duration, creation date, source flags, product status, errors, timings, detected
speaker count when diarization provides one, and the local model and VoicePen app
version used for transcription with a separate transcript storage budget.
`Partial Transcript` means VoicePen saved non-empty transcript text but did not
process the full meeting. `Failed` means processing failed without usable text.
A saved recording awaiting model installation has pending transcription status.
Meeting entries are excluded from dictation usage totals and milestones. Meeting
transcripts can be copied, but Meeting Mode never auto-pastes output or exposes
an Insert Transcript action.

On desktop, the Meetings screen adopts the shared transcript workspace from
`shared-transcript-workspace` capability. Meetings provides meeting-specific rows, metadata, actions, search
fields, and focused-entry transcript loading to that shared layout. Search
filters loaded meeting summaries and previews locally by the transcript preview
or full text already available in an entry, recording date/time, status, error,
duration, audio source labels, ASR model, and app version. Opening the Meetings
screen must not read or decompress every saved full transcript.

Meeting Mode v1 captures both microphone input and system output audio where
available without requesting Apple system voice processing for microphone
capture. It automatically stops live recording at 120 minutes, composes the
captured sources into one continuous timeline and uses one authoritative
local recognition request. Eligible streaming requests consume the timeline
incrementally and may refresh decoder context during sustained silence.
Batch and retry requests use the complete master. VoicePen does not split
speech at fixed durations. Raw, mastered, and recovery meeting audio is stored as 16 kHz mono
16-bit PCM so long recordings use less disk space without lowering ASR sample
rate. The 120 minute limit applies to live capture only; local processing and
retry shall process available recovery audio beyond that duration. Meeting
system audio can be configured before
recording to capture all system audio, capture selected apps only, or capture
all system audio except selected apps. Selected apps are persisted by bundle
identifier with a display name for settings UI. If VoicePen cannot apply the
selected filter at recording start because the selected list is empty or no
selected-only app is currently running, it switches the setting back to all
system audio, surfaces a warning, and starts recording with all system audio.
v1 does not provide summaries,
action items, ticket drafts, engineering notes, pause, resume, playback,
waveforms, an audio player, export, speaker profiles, voice-profile linking or
creation, or transcript editing.

## Requirements

### Requirement: Meeting Recording Mode

VoicePen SHALL record microphone and system audio on an explicit Meeting action, process the recording locally and manage separate Meeting history, recovery and retry without automatic insertion.

#### Scenario: Meeting Mode starts before consent acknowledgment

- **WHEN** Meeting Mode starts before consent acknowledgment
- **THEN** VoicePen shall show the consent reminder first.

#### Scenario: Microphone permission is missing

- **WHEN** microphone permission is missing
- **THEN** VoicePen shall not start recording and shall identify microphone as missing.

#### Scenario: System output audio capture cannot start because permission is missing

- **WHEN** system output audio capture cannot start because permission is missing
- **THEN** VoicePen shall identify system audio permission as missing.

#### Scenario: Microphone permission is available and system output audio capture starts

- **WHEN** microphone permission is available and system output audio capture starts
- **THEN** VoicePen shall start one meeting session that captures microphone and system audio.

#### Scenario: Meeting Mode

- **WHEN** this capability applies
- **THEN** Meeting Mode shall not request Apple system voice processing for microphone or system audio capture.

#### Scenario: During Meeting recording, VoicePen

- **WHEN** this capability applies
- **THEN** During Meeting recording, VoicePen shall not change, mute, duck, restore, or call CoreAudio output-volume or output-mute APIs for the user's speaker or other output device.

#### Scenario: Push-to-talk may run while meeting capture is recording or processing and

- **WHEN** this capability applies
- **THEN** Push-to-talk may run while meeting capture is recording or processing and shall not pause, stop, or restart meeting capture.

#### Scenario: Meeting capture is recording or processing

- **WHEN** the meeting capture is recording or processing
- **THEN** push-to-talk shall not run its own default-input gain boost and shall not restore output-related gain levels.

#### Scenario: Meeting capture is active

- **WHEN** the meeting capture is active
- **THEN** push-to-talk output may be present in meeting audio; V1 does not filter out meeting-side dictation speech.

#### Scenario: Push-to-talk and meeting ASR requests

- **WHEN** this capability applies
- **THEN** Push-to-talk and meeting ASR shall share serialized inference on their selected backend. A push-to-talk timeout shall remain local to that request.

#### Scenario: If push-to-talk errors or times out during Meeting recording/processing, meeting capture state and processing

- **WHEN** this capability applies
- **THEN** If push-to-talk errors or times out during Meeting recording/processing, meeting capture state and processing state shall stay unchanged.

#### Scenario: Meeting audio is written to temporary, mastered, or recovery files

- **WHEN** meeting audio is written to temporary, mastered, or recovery files
- **THEN** VoicePen shall store it as 16 kHz mono 16-bit PCM.

#### Scenario: Meeting microphone and system-audio capture

- **WHEN** this capability applies
- **THEN** Meeting microphone and system-audio capture shall preserve sequential converter state and shall not perform synchronous disk writes from a realtime audio callback.

#### Scenario: Normal Meeting stop

- **WHEN** this capability applies
- **THEN** Normal Meeting stop shall stop each Core Audio source, drain callback work already submitted by that source, and close its asynchronous writer before finalizing recognition or starting batch processing.

#### Scenario: Shall reject an affected source as incomplete when its finalized readable audio duration materially

- **WHEN** this capability applies
- **THEN** VoicePen shall reject an affected source as incomplete when its finalized readable audio duration materially differs from the duration accepted by its capture writer or from the source capture timeline instead of silently treating time-compressed audio as synchronized.

#### Scenario: Meeting audio capture does not start within 10 seconds

- **WHEN** meeting audio capture does not start within 10 seconds
- **THEN** VoicePen shall leave the recording state and surface a capture timeout error.

#### Scenario: Meeting audio capture start is canceled or times out after one source has started

- **WHEN** meeting audio capture start is canceled or times out after one source has started
- **THEN** VoicePen shall stop any partially started audio sources before leaving the recording state.

#### Scenario: Meeting Mode v1

- **WHEN** this capability applies
- **THEN** Meeting Mode v1 shall not request or use screen capture for meeting recording.

#### Scenario: Recording is active

- **WHEN** the recording is active
- **THEN** the Meetings header shall keep a compact cancel action and switch the primary start recording button in place to Stop instead of showing a separate Stop button.

#### Scenario: Recording is active 2

- **WHEN** the recording is active
- **THEN** VoicePen shall show a pulsing recording indicator in the Meetings header stop action and in the persistent status panel so users can notice that capture is still running.

#### Scenario: Recording is active 3

- **WHEN** the recording is active
- **THEN** the persistent status panel shall show the meeting recording limit in minutes.

#### Scenario: Recording is canceled

- **WHEN** recording is canceled
- **THEN** VoicePen shall delete temporary audio and not create meeting history.

#### Scenario: Saved Meeting recordings are enabled

- **WHEN** saved Meeting recordings are enabled
- **THEN** VoicePen shall schedule one archive of the stopped meeting's unprocessed mixed audio.

#### Scenario: Saved Meeting audio copying or pruning is scheduled

- **WHEN** saved Meeting audio copying or pruning is scheduled
- **THEN** VoicePen shall continue voice leveling, transcription, recovery audio, and history handling while audio is copied, then finish copying before temporary captured sources are removed.

#### Scenario: Meeting saved-audio copying fails

- **WHEN** Meeting saved-audio copying fails
- **THEN** VoicePen shall log the failure asynchronously and continue Meeting processing without changing transcription, retry, recovery audio, or history behavior.

#### Scenario: Saved Meeting audio copy succeeds for a recording that creates a meeting history entry

- **WHEN** a saved Meeting audio copy succeeds for a recording that creates a meeting history entry
- **THEN** VoicePen shall associate the archived mixed audio file with that meeting history entry.

#### Scenario: Retrying a failed or partial Meeting recording

- **WHEN** this capability applies
- **THEN** Retrying a failed or partial Meeting recording shall not create a duplicate saved meeting mix.

#### Scenario: Canceling an active Meeting recording

- **WHEN** this capability applies
- **THEN** Canceling an active Meeting recording shall not save Meeting audio.

#### Scenario: Recording is stopped and audio is not discarded as all-silent preprocessing

- **WHEN** recording is stopped and audio is not discarded as all-silent preprocessing
- **THEN** VoicePen shall save one meeting entry with locally recognized text or a pending transcription when the required model is missing.

#### Scenario: Recording is stopped and decoding returns model metadata

- **WHEN** recording is stopped and decoding returns model metadata
- **THEN** VoicePen shall save the app version used for that decoding alongside the local model metadata.

#### Scenario: Recording is stopped

- **WHEN** recording is stopped
- **THEN** the saved meeting duration shall use the active wall-clock recording duration, not the sum of microphone and system audio source durations.

#### Scenario: Active recording reaches the 120 minute limit

- **WHEN** active recording reaches the 120 minute limit
- **THEN** VoicePen shall automatically stop recording and start local transcription.

#### Scenario: Active recording is still running 5 minutes before the 120 minute limit

- **WHEN** active recording is still running 5 minutes before the 120 minute limit
- **THEN** VoicePen shall show one non-blocking user notification that recording is still running and shall open the VoicePen window to the Meetings screen when the user clicks it.

#### Scenario: Active recording stops or is canceled before the 5-minute reminder point

- **WHEN** active recording stops or is canceled before the 5-minute reminder point
- **THEN** VoicePen shall not show the limit reminder for that recording.

#### Scenario: Configured live recording limit is shorter than the reminder lead time

- **WHEN** a configured live recording limit is shorter than the reminder lead time
- **THEN** VoicePen shall skip the reminder and keep automatic stop behavior unchanged.

#### Scenario: Recording reaches the 120 minute limit and transcription produces usable transcript text

- **WHEN** recording reaches the 120 minute limit and transcription produces usable transcript text
- **THEN** VoicePen shall save the meeting without marking it failed or partial solely because the limit was reached.

#### Scenario: Recovered audio metadata extends beyond the readable audio frames

- **WHEN** recovered audio metadata extends beyond the readable audio frames
- **THEN** VoicePen shall clamp mastering to readable source audio and preserve the remaining meeting timeline as silence.

#### Scenario: Retrying a failed or partial meeting with available recovery audio longer than 120 minutes

- **WHEN** retrying a failed or partial meeting with available recovery audio longer than 120 minutes
- **THEN** VoicePen shall process the available recovery audio beyond 120 minutes instead of rejecting or truncating it because of the recording limit.

#### Scenario: Local transcription runs but produces no usable transcript text

- **WHEN** local transcription runs but produces no usable transcript text
- **THEN** VoicePen shall save the meeting as failed even if capture or processing was incomplete.

#### Scenario: Meeting history rows

- **WHEN** this capability applies
- **THEN** Meeting history rows shall not let technical incomplete-capture or incomplete-processing flags override the product status shown to the user.

#### Scenario: Saved meeting duration is shorter than one minute

- **WHEN** a saved meeting duration is shorter than one minute
- **THEN** meeting history items shall display the duration in seconds instead of fractional minutes.

#### Scenario: Stopped meeting audio is processing

- **WHEN** the stopped meeting audio is processing
- **THEN** VoicePen shall show that transcript processing is underway in the persistent status panel without showing microphone or system audio as unavailable.

#### Scenario: Stopped meeting audio is processing 2

- **WHEN** the stopped meeting audio is processing
- **THEN** VoicePen shall report phase progress without inventing fixed-duration ASR chunk progress.

#### Scenario: Meeting diarization is expected after ASR

- **WHEN** Meeting diarization is expected after ASR
- **THEN** determinate processing progress shall not show 100% until speaker analysis, transcript formatting, and saving have finished.

#### Scenario: The complete Meeting master is inside one local ASR request

- **WHEN** a batch request is processing the complete Meeting master
- **THEN** VoicePen shall show generic transcript processing status without a determinate percentage.

#### Scenario: Transcription completes successfully

- **WHEN** transcription completes successfully
- **THEN** VoicePen shall delete temporary audio and shall keep recovery audio retryable for 24 hours from successful processing completion.

#### Scenario: Transcription fails or saves only a partial transcript

- **WHEN** transcription fails or saves only a partial transcript
- **THEN** VoicePen shall delete temporary audio but keep a local recovery audio copy for retry for 7 days.

#### Scenario: Cleans stale temporary audio on startup

- **WHEN** VoicePen cleans stale temporary audio on startup
- **THEN** it shall remove old VoicePen-owned meeting `.caf` temporary audio as well as old VoicePen-owned `.wav` temporary audio.

#### Scenario: Retry processing succeeds

- **WHEN** retry processing succeeds
- **THEN** VoicePen shall update the same meeting history entry and keep recovery audio retryable for 24 hours from successful retry completion.

#### Scenario: Retry processing succeeds from an existing recovery audio copy

- **WHEN** retry processing succeeds from an existing recovery audio copy
- **THEN** VoicePen shall refresh the recovery manifest expiration without duplicating the retained audio files.

#### Scenario: Retry processing fails

- **WHEN** retry processing fails
- **THEN** VoicePen shall keep the same meeting history entry retryable without extending the original recovery audio expiration.

#### Scenario: Recovery audio expires

- **WHEN** recovery audio expires
- **THEN** VoicePen shall delete the audio, keep the meeting history entry, and make retry unavailable.

#### Scenario: Meeting processing does not complete within the processing timeout

- **WHEN** meeting processing does not complete within the processing timeout
- **THEN** VoicePen shall cancel processing, leave the meeting processing state, surface a timeout error, and keep recovery audio retryable instead of saving a completed meeting transcript.

#### Scenario: Stopped meeting audio is processing 3

- **WHEN** the stopped meeting audio is processing
- **THEN** VoicePen shall expose a compact cancel action in the persistent status panel.

#### Scenario: User cancels stopped meeting processing

- **WHEN** the user cancels stopped meeting processing
- **THEN** VoicePen shall cancel the in-flight local processing immediately, leave the meeting processing state, clear processing progress and temporary processing artifacts, and keep the meeting audio retryable.

#### Scenario: User cancels retry processing for an existing meeting entry

- **WHEN** the user cancels retry processing for an existing meeting entry
- **THEN** VoicePen shall cancel the in-flight retry processing, clear retry processing artifacts, and leave the existing meeting entry and recovery audio unchanged.

#### Scenario: Default meeting processing timeout

- **WHEN** this capability applies
- **THEN** The default meeting processing timeout shall be sized for the 120-minute recording limit and shall be at least 4 hours, so valid long local ASR plus diarization runs are not canceled solely because they are slower than short dictation.

#### Scenario: One captured source is silent but another source contains speech

- **WHEN** one captured source is silent but another source contains speech
- **THEN** VoicePen shall keep the audible source in the mastered recording and continue processing the meeting.

#### Scenario: Microphone and system audio overlap

- **WHEN** microphone and system audio overlap
- **THEN** VoicePen shall normalize their useful speech levels independently, mix them with headroom, and prevent sample clipping before transcription.

#### Scenario: Meeting mastering

- **WHEN** VoicePen prepares the complete master for batch processing or retry
- **THEN** Meeting mastering shall use one consistent gain across the complete timeline so internal processing-block boundaries do not introduce level jumps or clicks.

#### Scenario: Meeting voice leveling is enabled

- **WHEN** Meeting voice leveling is enabled for batch processing or retry
- **THEN** VoicePen shall best-effort render the complete mastered recording through system dynamics and peak limiting once before transcription.

#### Scenario: Meeting voice leveling fails

- **WHEN** Meeting voice leveling fails
- **THEN** VoicePen shall continue transcribing the ordinary mastered recording and keep a diagnostic note.

#### Scenario: All captured sources are rejected as audio silence before local transcription

- **WHEN** all captured sources are rejected as audio silence before local transcription
- **THEN** VoicePen shall delete temporary audio, show an informational alert, and not save a meeting entry or recovery audio.

#### Scenario: Local transcription returns empty text or text that is fully removed as known transcript

- **WHEN** local transcription returns empty text or text that is fully removed as known transcript artifacts
- **THEN** VoicePen shall keep the failed meeting entry path.

#### Scenario: Local transcription returns known short subtitle or outro artifact lines such as "Субтитры сделал

- **WHEN** local transcription returns known short subtitle or outro artifact lines such as "Субтитры сделал ...", "Субтитры создавал ...", "Добавил субтитры ...", or "Продолжение следует..."
- **THEN** VoicePen shall remove those lines from meeting transcripts before saving history.

#### Scenario: Meeting system audio source is set to all system audio

- **WHEN** Meeting system audio source is set to all system audio
- **THEN** VoicePen shall build a global system output tap.

#### Scenario: Meeting system audio source is set to selected apps only

- **WHEN** Meeting system audio source is set to selected apps only
- **THEN** VoicePen shall build a non-exclusive app-filtered system output tap for the selected bundle identifiers.

#### Scenario: Meeting system audio source is set to all except selected apps

- **WHEN** Meeting system audio source is set to all except selected apps
- **THEN** VoicePen shall build an exclusive app-filtered system output tap excluding the selected bundle identifiers.

#### Scenario: Current macOS release does not support bundle-ID system audio taps

- **WHEN** the current macOS release does not support bundle-ID system audio taps
- **THEN** VoicePen shall resolve selected bundle identifiers to CoreAudio process object IDs and build the app-filtered tap instead of failing capture solely because bundle-ID filtering is unavailable.

#### Scenario: Selected apps only has no selected apps at recording start

- **WHEN** selected apps only has no selected apps at recording start
- **THEN** VoicePen shall persistently switch Meeting system audio source to all system audio, surface a warning, and start recording.

#### Scenario: Selected apps only has no selected app running at recording start

- **WHEN** selected apps only has no selected app running at recording start
- **THEN** VoicePen shall persistently switch Meeting system audio source to all system audio, surface a warning, and start recording.

#### Scenario: All except selected apps has no selected apps at recording start

- **WHEN** all except selected apps has no selected apps at recording start
- **THEN** VoicePen shall persistently switch Meeting system audio source to all system audio, surface a warning, and start recording.

#### Scenario: Meeting system audio source mode and selected app list

- **WHEN** this capability applies
- **THEN** Meeting system audio source mode and selected app list shall persist across launches; invalid stored modes fall back to all system audio and invalid app entries are ignored.

#### Scenario: Meeting system audio source is set to all system audio 2

- **WHEN** Meeting system audio source is set to all system audio
- **THEN** the Settings screen shall hide the selected-app controls.

#### Scenario: Meeting system audio source is set to selected apps only or all except selected

- **WHEN** Meeting system audio source is set to selected apps only or all except selected apps
- **THEN** the Settings screen shall show selected-app controls and allow choosing one or more macOS `.app` bundles at once.

#### Scenario: Settings screen Meeting system audio source control changes

- **WHEN** the Settings screen Meeting system audio source control changes
- **THEN** VoicePen shall persist the selected mode and hide or show selected-app controls without SwiftUI publishing warnings.

#### Scenario: One source fails mid-recording

- **WHEN** one source fails mid-recording
- **THEN** VoicePen shall stop capture and preserve incomplete-source metadata without marking a successfully processed transcript as `Partial Transcript`.

#### Scenario: Microphone and system audio overlap 2

- **WHEN** microphone and system audio overlap
- **THEN** VoicePen shall merge their readable samples into one continuous timeline master so dialogue order follows meeting time instead of source order.

#### Scenario: Meeting processing

- **WHEN** this capability applies
- **THEN** Meeting processing shall use one authoritative local ASR request for the complete timeline and shall not reset decoder context at fixed one-minute boundaries. A discarded speculative attempt may fall back to one complete batch request.

#### Scenario: Each initial or retry Meeting processing run

- **WHEN** this capability applies
- **THEN** Each initial or retry Meeting processing run shall snapshot the current custom dictionary once and pass its language-aware glossary prompt to that complete-master local ASR request.

#### Scenario: Meeting processing 2

- **WHEN** this capability applies
- **THEN** Meeting processing shall apply the same deterministic custom-dictionary normalization as dictation to recognized content before saving, without changing transcript timecodes or speaker labels.

#### Scenario: Push-to-talk may overlap the same default-input AudioUnit path with meeting microphone capture without requiring

- **WHEN** this capability applies
- **THEN** Push-to-talk may overlap the same default-input AudioUnit path with meeting microphone capture without requiring a manual double-capture gate.

#### Scenario: Meeting transcript timecodes

- **WHEN** this capability applies
- **THEN** Meeting transcript timecodes shall be controlled by a persistent Settings screen setting that is enabled by default.

#### Scenario: Meeting transcript timecodes are enabled

- **WHEN** Meeting transcript timecodes are enabled
- **THEN** meeting transcripts shall include meeting-relative timecodes for each transcribed segment returned by local transcription; audio without returned segments shall not receive synthetic timecodes.

#### Scenario: Meeting transcript timecodes are enabled 2

- **WHEN** Meeting transcript timecodes are enabled
- **THEN** VoicePen shall request fine-grained timestamp decoding from local models and shall trim leading or trailing inactive source-audio time from displayed segment intervals when source activity is available.

#### Scenario: Meeting diarization

- **WHEN** this capability applies
- **THEN** Meeting diarization shall be controlled by a persistent Settings screen setting in the Meeting features section.

#### Scenario: Meeting diarization settings help

- **WHEN** this capability applies
- **THEN** Meeting diarization settings help shall describe experimental speaker labels from a separate local diarization model.

#### Scenario: Meeting diarization is enabled and the local diarization model is installed

- **WHEN** Meeting diarization is enabled and the local diarization model is installed
- **THEN** VoicePen shall warm the diarization model automatically at app start, after enabling the setting, and after a successful diarization model download.

#### Scenario: Model settings

- **WHEN** this capability applies
- **THEN** Model settings shall keep the Meeting diarization model lifecycle limited to download, progress, status, and delete controls while diarization runtime loading occurs only on demand for analysis.

#### Scenario: User starts a Meeting diarization model download

- **WHEN** the user starts a Meeting diarization model download
- **THEN** VoicePen shall expose download progress state, retry transient artifact download failures, and log the download start, model artifact stages, retry attempts, completion, cancellation, and failure.

#### Scenario: Meeting diarization model installation

- **WHEN** this capability applies
- **THEN** Meeting diarization model installation shall download the bundled immutable Nemotron offline artifact list using the configured model-download proxy, without querying a remote manifest.

#### Scenario: Verify and transactionally install diarization files

- **WHEN** this capability applies
- **THEN** VoicePen shall verify every Nemotron file byte size and SHA-256 digest in a staging directory, write its revision-bound completion marker and atomically replace the managed model directory only after the complete installation is verified. Download failure or cancellation shall preserve the previous installation.

#### Scenario: Proxy settings exist in the local environment settings file

- **WHEN** proxy settings exist in the local environment settings file
- **THEN** Meeting diarization model downloads shall use the same proxy configuration as transcription model downloads.

#### Scenario: Meeting diarization runs

- **WHEN** Meeting diarization runs
- **THEN** VoicePen shall log enough diagnostics to identify whether missing speaker labels came from model loading, backend pipeline execution, backend speaker-turn output, VoicePen turn postprocessing, or transcript speaker merge assignment.

#### Scenario: Meeting processing runs

- **WHEN** Meeting processing runs
- **THEN** VoicePen shall log diarization and complete-master transcription elapsed times so short-recording latency can be traced to the expensive stage.

#### Scenario: Meeting diarization is enabled and the local diarization model is available

- **WHEN** Meeting diarization is enabled and the local diarization model is available
- **THEN** VoicePen shall run diarization as a separate offline pass after ASR produces timestamped transcript regions.

#### Scenario: Meeting diarization 2

- **WHEN** this capability applies
- **THEN** Meeting diarization shall consume the full merged meeting timeline master in 16 kHz mono format, and VoicePen shall not compact ASR speech regions for diarization.

#### Scenario: Meeting diarization 3

- **WHEN** this capability applies
- **THEN** Meeting diarization shall use a VoicePen backend contract that returns speaker turns for the meeting timeline; VoicePen is responsible for remapping those turns to transcript regions before output formatting.

#### Scenario: Meeting diarization 4

- **WHEN** this capability applies
- **THEN** Meeting diarization shall use the `.nemotron` backend.

#### Scenario: Meeting diarization UI

- **WHEN** this capability applies
- **THEN** Meeting diarization UI shall not expose a backend selector.

#### Scenario: Legacy stored backend values including pyannote, sortformer, and invalid values

- **WHEN** this capability applies
- **THEN** `legacy` stored backend values including `speakerKit`, `pyannote`, `sortformer`, and invalid values SHALL normalize to `.nemotron`.

#### Scenario: For .nemotron backend load/warm/diarize, VoicePen

- **WHEN** this capability applies
- **THEN** For `.nemotron` backend load/warm/diarize, VoicePen shall use local-only files through the Nemotron offline runtime without invoking download APIs.

#### Scenario: Shall not prompt users for an expected Meeting diarization speaker count before running Meeting

- **WHEN** this capability applies
- **THEN** VoicePen shall not prompt users for an expected Meeting diarization speaker count before running Meeting diarization.

#### Scenario: Meeting diarization is enabled and ASR timestamp regions are usable

- **WHEN** Meeting diarization is enabled and ASR timestamp regions are usable
- **THEN** VoicePen shall request diarization even for short recordings.

#### Scenario: Shall store the detected speaker count returned in meeting transcript speaker labels as the

- **WHEN** this capability applies
- **THEN** VoicePen shall store the detected speaker count returned in meeting transcript speaker labels as the saved meeting speaker count.

#### Scenario: Meeting diarization postprocessing

- **WHEN** this capability applies
- **THEN** Meeting diarization postprocessing shall remove tiny turns, merge nearby turns from the same speaker, smooth short speaker flips, and avoid creating new speakers from uncertain regions.

#### Scenario: Meeting transcript speaker labels

- **WHEN** this capability applies
- **THEN** Meeting transcript speaker labels shall assign speakers from diarization turns by word timestamp overlap when word timestamps are available, and by ASR segment overlap or midpoint when word timestamps are unavailable; VoicePen shall not invent labels for transcript spans that have no diarization overlap.

#### Scenario: Meeting diarization model warmup and load diagnostics

- **WHEN** this capability applies
- **THEN** Meeting diarization load and analysis diagnostics SHALL validate that the local `.nemotron` pipeline can load and execute, and log timing and progress summaries to identify setup/load failures. Explicit diagnostic warmup SHALL release the runtime after validation.

#### Scenario: Meeting transcript speaker labels 2

- **WHEN** this capability applies
- **THEN** Meeting transcript speaker labels shall avoid splitting ASR segments on every tiny speaker boundary; splits shall be limited to meaningful text/time groups.

#### Scenario: Consecutive timestamped transcript fragments have the same detected speaker and are separated only by

- **WHEN** consecutive timestamped transcript fragments have the same detected speaker and are separated only by a short pause
- **THEN** VoicePen shall combine them into readable bounded lines while preserving speaker changes and the combined time range.

#### Scenario: Bundled model manifest

- **WHEN** this capability applies
- **THEN** The bundled model manifest shall expose transcription models independently from Meeting diarization models.

#### Scenario: Meeting transcription ends with repeated short identical transcript segments that are likely local model

- **WHEN** Meeting transcription ends with repeated short identical transcript segments that are likely local model silence hallucinations
- **THEN** VoicePen shall remove that repeated tail before saving the meeting transcript.

#### Scenario: Meeting diarization is enabled

- **WHEN** Meeting diarization is enabled
- **THEN** VoicePen shall request segment timestamps from the local transcription backend even when transcript timecodes are not displayed.

#### Scenario: Meeting diarization is unavailable or fails

- **WHEN** Meeting diarization is unavailable or fails
- **THEN** VoicePen shall keep the transcript rather than failing the meeting solely because speaker labels could not be produced.

#### Scenario: Meeting diarization produces structured speakers for a saved meeting

- **WHEN** Meeting diarization produces structured speakers for a saved meeting
- **THEN** VoicePen shall save the detected speaker count on that meeting history entry.

#### Scenario: Meeting recording starts while the selected transcription model warmup is in progress

- **WHEN** Meeting recording starts while the selected transcription model warmup is in progress
- **THEN** VoicePen shall keep that warmup running instead of canceling it, so first meeting processing can reuse the warmed model when possible.

#### Scenario: Transcript exists

- **WHEN** transcript exists
- **THEN** VoicePen shall let the user copy it without calling any LLM provider.

#### Scenario: Meetings opens on desktop

- **WHEN** Meetings opens on desktop
- **THEN** VoicePen shall use the shared transcript workspace described in `shared-transcript-workspace` capability.

#### Scenario: Meeting search

- **WHEN** this capability applies
- **THEN** Meeting search shall filter loaded meeting summaries and previews locally by transcript preview or full transcript text already available in an entry, recording date/time, status, error, duration, audio source labels, ASR model, and VoicePen app version.

#### Scenario: Meeting search 2

- **WHEN** this capability applies
- **THEN** Meeting search shall not read or decompress every saved full transcript when the Meetings screen opens.

#### Scenario: Meetings renders the shared transcript workspace

- **WHEN** Meetings renders the shared transcript workspace
- **THEN** VoicePen shall pass precomputed text metrics, text revision with content identity, visible entry IDs, day groups, and timecode presence snapshots so hover, selection, and metadata refreshes do not rescan every visible meeting entry or the focused full transcript while still updating the editor when two entries have the same local revision.

#### Scenario: Meeting search has no matches

- **WHEN** Meeting search has no matches
- **THEN** VoicePen shall show an empty state that communicates no meetings were found and suggests trying another query.

#### Scenario: Main VoicePen window is focused

- **WHEN** the main VoicePen window is focused
- **THEN** Command-R shall start Meeting recording when no capture is active and stop Meeting recording when capture is active, regardless of the selected section or active keyboard layout.

#### Scenario: Meeting detail

- **WHEN** this capability applies
- **THEN** Meeting detail shall show the focused transcript in the shared center workspace and copy the full saved transcript through the shared center copy action.

#### Scenario: Failed meeting has no transcript

- **WHEN** a failed meeting has no transcript
- **THEN** the center workspace shall show the saved error text.

#### Scenario: Meeting detail 2

- **WHEN** this capability applies
- **THEN** Meeting detail shall show Status, Recording, Duration, Audio sources, Processing, Speakers detected, and Actions in the right sidebar.

#### Scenario: Meeting detail 3

- **WHEN** this capability applies
- **THEN** Meeting detail shall keep the full-transcript Copy action in the editor header and avoid duplicating it in the right sidebar.

#### Scenario: Meeting detail 4

- **WHEN** this capability applies
- **THEN** Meeting detail shall keep Delete recording in the right sidebar as the bottom destructive action, after the scrollable metadata content.

#### Scenario: Meeting detail has one or more existing archived saved-recording audio files

- **WHEN** a Meeting detail has one or more existing archived saved-recording audio files
- **THEN** VoicePen shall show a Reveal in Finder action in the right sidebar after the metadata content.

#### Scenario: Meeting detail Reveal in Finder

- **WHEN** this capability applies
- **THEN** Meeting detail Reveal in Finder shall use only saved-recordings archive files and shall not reveal short-lived recovery audio retained for retry.

#### Scenario: Meeting detail has no archived saved-recording audio file, or all archived files no longer

- **WHEN** a Meeting detail has no archived saved-recording audio file, or all archived files no longer exist
- **THEN** VoicePen shall hide the Reveal in Finder action.

#### Scenario: Meeting detail Speakers detected

- **WHEN** this capability applies
- **THEN** Meeting detail Speakers detected shall show the saved structured speaker count when present, and `—` when a count was not produced.

#### Scenario: Meeting detail 5

- **WHEN** this capability applies
- **THEN** Meeting detail shall not infer voice profiles or show speaker identity/profile actions.

#### Scenario: Meeting detail actions in this stage

- **WHEN** this capability applies
- **THEN** Meeting detail actions in this stage shall include Copy transcript in the editor and Delete recording in the right sidebar; existing retry may remain available for recoverable audio.

#### Scenario: Meeting detail 6

- **WHEN** this capability applies
- **THEN** Meeting detail shall not expose playback, waveform, audio player, export, speaker profile, voice-profile linking or creation, transcript editing, Insert Transcript, or auto-paste actions.

#### Scenario: Meeting detail Copy transcript action

- **WHEN** this capability applies
- **THEN** Meeting detail Copy transcript action shall show temporary copied feedback after copying a transcript.

#### Scenario: Meeting detail with saved transcript is open and Command-C is pressed while no focused

- **WHEN** a Meeting detail with saved transcript is open and Command-C is pressed while no focused text input or selected transcript range handles the copy command
- **THEN** VoicePen shall copy the full saved transcript regardless of the active keyboard layout.

#### Scenario: Transcript text is selected in the editor

- **WHEN** transcript text is selected in the editor
- **THEN** Command-C shall preserve the standard selected-text copy behavior instead of copying the full transcript.

#### Scenario: Meeting detail Command-C full-transcript copy

- **WHEN** this capability applies
- **THEN** Meeting detail Command-C full-transcript copy shall show the same temporary copied feedback as the editor Copy action.

#### Scenario: Copy transcript feedback

- **WHEN** this capability applies
- **THEN** Copy transcript feedback shall keep stable dimensions while switching between normal and copied states.

#### Scenario: Meetings screen opens

- **WHEN** the Meetings screen opens
- **THEN** VoicePen shall load meeting history list metadata and transcript previews without reading or decompressing every saved full transcript.

#### Scenario: Meeting history entry becomes focused

- **WHEN** a meeting history entry becomes focused
- **THEN** VoicePen shall load and decompress the full transcript for that focused entry only.

#### Scenario: New meeting history row appears in the Meetings list

- **WHEN** a new meeting history row appears in the Meetings list
- **THEN** its text shall be visible immediately without requiring the user to scroll the list first.

#### Scenario: Meeting list preview text

- **WHEN** this capability applies
- **THEN** Meeting list preview text shall omit leading transcript timecodes while preserving transcript text and speaker labels.

#### Scenario: Meetings list has entries from multiple local calendar days

- **WHEN** the Meetings list has entries from multiple local calendar days
- **THEN** VoicePen shall group the list into sticky day sections while preserving newest-first entry order within each day.

#### Scenario: Meeting detail 7

- **WHEN** this capability applies
- **THEN** Meeting detail shall not expose an Insert Transcript action and shall never auto-paste meeting output.

#### Scenario: Local ASR internally windows a long meeting master

- **WHEN** local ASR internally windows a long meeting master
- **THEN** VoicePen shall preserve chronological transcript order.

#### Scenario: Meetings are deleted

- **WHEN** meetings are deleted
- **THEN** VoicePen shall delete meeting rows and leave dictation history unchanged.

#### Scenario: Meeting detail 8

- **WHEN** this capability applies
- **THEN** Meeting detail shall show user-facing processing information: the local model that decoded the meeting, the app version used for decoding when it is known, the total processing time, and saved per-stage pipeline timings for preprocessing, ASR, and diarization when those timings were produced, without exposing backend/version metadata as a primary detail.

#### Scenario: Meeting detail 9

- **WHEN** this capability applies
- **THEN** Meeting detail shall show Meeting transcript timecode status only when the feature is unavailable or not produced for that saved transcript; when timecodes are present in the transcript, the detail shall not duplicate that obvious status as metadata.

### Requirement: GigaAM Meeting recordings support timing-based speaker labeling

When Meeting timing or speaker labeling is enabled, VoicePen SHALL derive usable word positions from the selected GigaAM recognition result and use the existing local Meeting speaker analysis to produce timecodes or speaker-labeled text. It SHALL NOT run a second recognizer or infer speech timing from fixed processing-window boundaries. This supersedes the initial text-only GigaAM Meeting limitation.

#### Scenario: GigaAM Meeting with two detected speakers

- **WHEN** GigaAM supplies valid aligned words for a Meeting and the local diarizer identifies two speakers
- **THEN** VoicePen saves the transcript with both speaker labels and a speaker count of two

#### Scenario: GigaAM Meeting requests timecodes without speaker labels

- **WHEN** a GigaAM Meeting has transcript timecodes enabled and diarization disabled
- **THEN** VoicePen formats the recognized speech with timecodes without running speaker analysis

#### Scenario: Aligned word timing is unavailable

- **WHEN** GigaAM returns text but no valid word alignment
- **THEN** VoicePen retains the recognized text and does not invent speaker labels or timestamps

#### Scenario: Retry a saved GigaAM Meeting

- **WHEN** a previously text-only GigaAM Meeting still has retained recovery audio and is retried with speaker labeling enabled
- **THEN** VoicePen can regenerate the transcript and speaker count from that audio without changing unrelated history entries

#### Scenario: Meeting history

- **WHEN** this capability applies
- **THEN** Meeting history shall not contribute to the general dictation minutes, word counts, streaks, or milestones.

#### Scenario: Main window activity bar

- **WHEN** this capability applies
- **THEN** The main window activity bar shall place Meetings immediately after Home and before Sessions.

#### Scenario: Meeting Mode is recording or processing

- **WHEN** the Meeting Mode is recording or processing
- **THEN** VoicePen shall show meeting-specific status icons in the menu bar and main window navigation.

#### Scenario: Meeting Mode is actively recording

- **WHEN** the Meeting Mode is actively recording
- **THEN** the menu bar icon shall show a clear recording indicator with a non-intrusive red pulse so the user can notice that capture is still running.

#### Scenario: OpenRouter

- **WHEN** this capability applies
- **THEN** OpenRouter shall not be called anywhere in Meeting Mode v1.

### Requirement: Meeting diarization uses Nemotron offline

VoicePen SHALL use Nemotron-3 offline through a pinned native Core ML runtime as its sole meeting diarization backend. The existing full-timeline input, transcript assignment, turn postprocessing and graceful failure contracts remain in force. VoicePen SHALL NOT force a supplied participant count or introduce new voice-merging heuristics in this migration.

#### Scenario: Fresh and legacy backend preferences

- **WHEN** settings are created or loaded with a current, legacy SpeakerKit, pyannote, sortformer or invalid backend value
- **THEN** subsequent processing uses the sole Nemotron offline backend without a backend selector
- **AND** existing saved meeting text and speaker counts remain unchanged until an explicit retry

#### Scenario: Verified model installation through the configured proxy

- **WHEN** a user downloads the diarization model
- **THEN** VoicePen downloads an immutable, bundled list of compiled Nemotron offline files through its configured model-download proxy, verifying each size and SHA-256
- **AND** only the complete verified installation replaces the managed diarization directory, including any obsolete SpeakerKit artifacts

#### Scenario: Download failure or cancellation

- **WHEN** an artifact fails verification or a download is canceled
- **THEN** no new completion marker is published and the previous installation is preserved
- **AND** a retry can complete a verified installation

#### Scenario: Existing SpeakerKit installation

- **WHEN** only old SpeakerKit artifacts are installed
- **THEN** VoicePen reports Nemotron as not installed and offers the existing model-download workflow
- **AND** no analysis silently falls back to SpeakerKit

#### Scenario: Local inference across a long meeting

- **WHEN** a successfully installed model analyzes successive portions of one full 16 kHz mono meeting timeline
- **THEN** inference performs no network downloads and carries the same recording's speaker state between portions
- **AND** speaker state is reset before a different recording, timeline coordinates are preserved, and the recording tail is retained

#### Scenario: Cancellation, reset and retry during inference

- **WHEN** inference is canceled or its runtime is reset
- **THEN** processing stops at an inference boundary, releases request-owned state and permits a later analysis without reusing speaker history from the interrupted recording

#### Scenario: Missing or corrupt installed files

- **WHEN** required files or the current completion marker are missing, or native model loading fails
- **THEN** VoicePen surfaces the existing not-installed or model-load failure state and retains the recognized transcript if diarization cannot complete

#### Scenario: VoicePen distribution

- **WHEN** the application is built for distribution
- **THEN** it uses the FluidAudio Nemotron implementation without linking SpeakerKit, WhisperKit or ArgmaxCore, without Python/PyTorch, and without FluidAudio's optional native text-normalization engine

#### Scenario: Installed diarization model remains unloaded while idle

- **WHEN** VoicePen starts, diarization is enabled, or a diarization model download completes
- **THEN** installed-file status remains available without automatically loading the diarization runtime
- **AND** the runtime is loaded on demand for analysis, while the next analysis can reload the local model

#### Scenario: Analysis finishes, fails or is canceled

- **WHEN** the final active diarization operation completes successfully, fails or is canceled
- **THEN** VoicePen immediately releases its retained diarization runtime and model references without an idle retention timer
- **AND** explicit diagnostic warmup also releases its runtime after validation

#### Scenario: Concurrent operations share the loaded runtime safely

- **WHEN** one diarization operation finishes while another is still loading or processing
- **THEN** completion of the first operation does not unload or invalidate the second operation's runtime
- **AND** the runtime is released after the last active operation completes

### Requirement: Meetings use the selected recognizer with supported features

Meeting processing and retry SHALL snapshot model and effective options once and route the entire master through shared recognition. Whisper keeps its shared client. GigaAM shares serialized inference with dictation and preserves text order and timing across decoder refreshes. Timing and diarization require effective timing support. Preserve model/app metadata, recovery and retry. Never auto-paste or infer timing from window boundaries.

#### Scenario: Process a complete Meeting with GigaAM

- **WHEN** an installed GigaAM model is selected for a Meeting processing run
- **THEN** one local request covering the full timeline produces saved text with GigaAM/app metadata and supported requested timing or speaker labels, without fixed-duration ASR splits, invented timecodes, or automatic insertion

#### Scenario: GigaAM is selected with Meeting timing preferences enabled

- **WHEN** saved Meeting timecodes or diarization preferences are enabled while GigaAM is selected
- **THEN** VoicePen preserves and applies those preferences using valid aligned token positions without requesting unsupported native timestamps or VAD, and retains recognized text if alignment is unavailable

#### Scenario: Retry a Meeting after selecting another recognizer

- **WHEN** the user retries recoverable Meeting audio after changing between Whisper and GigaAM
- **THEN** the retry captures the newly selected model and its effective capabilities, updates result metadata for that run, and preserves recovery audio and history rules

#### Scenario: Cancel GigaAM Meeting processing while dictation is waiting

- **WHEN** the user cancels a GigaAM Meeting request while dictation is queued on that backend
- **THEN** only the canceled request aborts, recovery audio remains retryable, no late Meeting success is saved, and the queued dictation can proceed after native execution is released

### Requirement: Recording remains available without transcription weights

VoicePen SHALL permit otherwise valid meeting capture without an installed speech recognizer and distinguish recording, transcription readiness and durable recovery in the meeting UI.

#### Scenario: Start without the selected model
- **WHEN** a meeting starts from Meetings or the menu with missing ASR weights
- **THEN** capture starts subject to existing consent and permissions, with an immediate nonblocking notice identifying the model and explaining that transcription can follow a later download
- **AND** recording state, source warnings, Stop and Cancel remain available without a forced download

#### Scenario: Model becomes available before Stop
- **WHEN** the selected recognizer is installed by Stop, including during recording
- **THEN** processing includes the meeting from its beginning without prompting for an installed model
- **AND** warmup, runtime failures and unavailable optional speaker models are distinguished from missing ASR weights

#### Scenario: Stop while the recognizer is missing
- **WHEN** manual or automatic Stop yields usable audio and the required ASR model is missing
- **THEN** VoicePen retains recovery audio for seven days from Stop independently of optional archiving, saves one meeting entry and ends active processing without waiting for installation
- **AND** after confirming persistence it surfaces the saved recording, actual local retry deadline, pending transcription, model name and actions to download and transcribe or defer, even when the main window was closed
- **AND** waiting alone never counts as a failed recording or partial transcript

#### Scenario: Saving fails
- **WHEN** recovery persistence or the history write fails
- **THEN** VoicePen reports the actual storage problem and whether audio remains available, preserves surviving sources for a save retry and withholds any unverified saved confirmation

#### Scenario: Reopen a recoverable meeting
- **WHEN** the user defers or reopens Meetings after relaunch
- **THEN** the row and detail distinguish saved audio from pending text, show actual recovery availability and offer the next valid action without an automatic download
- **AND** previously failed entries with usable recovery audio expose that availability and a retry path without guessing their historical failure cause

#### Scenario: Recovery becomes unavailable
- **WHEN** recovery audio expires, is deleted or becomes unreadable
- **THEN** VoicePen stops offering recovery from that copy and explains the reason on any remaining entry without promising recovery from an optional archive

### Requirement: Explicit download and transcription of one saved meeting

VoicePen SHALL bind a confirmed download-and-transcribe action to one meeting and one selected model. Other meetings SHALL remain untouched.

#### Scenario: Confirm and complete installation
- **WHEN** the user requests download and transcription for a saved meeting
- **THEN** VoicePen uses the shared confirmed download flow with progress and cancellation, joining an existing installation of the same model
- **AND** once verified and still eligible it automatically transcribes that meeting exactly once, updating the same entry and applying the normal successful recovery lifetime

#### Scenario: Download is interrupted
- **WHEN** confirmation is declined, download is cancelled, or installation or verification fails
- **THEN** the saved audio and original deadline remain, the entry explains how to continue and no transcription starts

#### Scenario: Continuation becomes stale
- **WHEN** the target is deleted, expires, the model changes, the app restarts or processing is busy before continuation
- **THEN** no stale completion starts work or recreates history, and a remaining eligible entry offers explicit transcription when available

#### Scenario: Use an already installed model
- **WHEN** a compatible selected model is ready after an unrelated installation or selection change
- **THEN** the user can explicitly transcribe the saved meeting with that model without downloading again or automatically processing other entries

### Requirement: Background recognition of the complete meeting timeline

VoicePen SHALL perform local recognition during eligible GigaAM v4 meeting capture, including default meeting settings. One continuous recognition session MAY consume the master incrementally and finalize at Stop. Whole-file rendering before ASR applies to the batch route. Both routes SHALL preserve the continuous timeline and requested processing semantics.

#### Scenario: Recognize while capture continues
- **WHEN** a ready supported GigaAM meeting receives microphone and system audio during capture
- **THEN** recognition advances before Stop on their synchronized timeline, respecting input processing, overlap, silence, leveling and source interruptions
- **AND** no provisional text is inserted, copied or committed as meeting history

#### Scenario: Complete the successful path
- **WHEN** manual or automatic Stop drains the last captured audio and streaming coverage is complete
- **THEN** VoicePen finishes only outstanding audio and final processing without re-recognizing the complete meeting
- **AND** it preserves first and last speech, chronological text, normalization, real timecodes, requested supported speaker attribution, metadata, recovery and no-speech rules with at most one final entry

#### Scenario: Preserve complete processing on fallback
- **WHEN** capture starts with an unsupported or cold model, options change, input coverage or timing is uncertain, or the stream fails or falls behind
- **THEN** capture continues independently and VoicePen discards incompatible work, processing the complete recording once after Stop if the model is available
- **AND** missing weights follow the saved-meeting path, and retries use the selected recognizer with the original complete audio

#### Scenario: Share resources with push-to-talk
- **WHEN** dictation starts during a long meeting or recognition is overloaded
- **THEN** capture writers continue independently, speculative memory stays bounded and dictation can proceed without waiting for meeting Stop

#### Scenario: Cancel or time out
- **WHEN** capture is cancelled or stopped processing is cancelled or times out
- **THEN** any late result is ignored, capture cancellation discards temporary audio without history, and processing cancellation or timeout preserves recoverable meeting audio

### Requirement: Preserve speech across pauses and speaker transitions

VoicePen SHALL keep one chronological meeting recognition request and preserve separate utterances across sustained pauses, including changes in language. A streaming decoder MAY refresh its context during a verified pause. It SHALL retain the full audio timeline and preserve aligned text exactly once without fixed-time splits.

#### Scenario: Another language follows silence
- **WHEN** a supported English phrase follows Russian speech across a sustained pause or the order is reversed
- **THEN** both utterances appear in order at their original offsets, including when speaker labels are disabled
- **AND** continuous speech, brief pauses and packet boundaries alone do not trigger a reset

#### Scenario: A weak boundary occurs among reliable speaker turns
- **WHEN** several supported speaker groups share one segment and a short ambiguous word overlaps their boundary
- **THEN** reliable groups retain their respective labels and the boundary word stays with its supported speaker without duplicating text or inventing a label for isolated silence
