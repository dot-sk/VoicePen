# Local Transcription And Model Handling Specification

## Purpose

VoicePen needs usable offline transcription while model files are large, backend-specific, and installed only after user confirmation.

## Requirements

### Requirement: Local Transcription And Model Handling

VoicePen SHALL load a bundled manifest, offer compatible local models with plain-language names, select a compatible model, route transcription and downloads by backend, verify required artifacts, support download proxies, retire obsolete selections and app-managed downloads, and report acceleration diagnostics. Cloud fallback, unconfirmed automatic downloads and public model marketplaces are excluded.

#### Scenario: Saved selected model is missing or incompatible

- **WHEN** the saved selected model is missing or incompatible
- **THEN** VoicePen shall use and persist the recommended model.

#### Scenario: Shows local transcription model choices

- **WHEN** VoicePen shows local transcription model choices
- **THEN** it shall expose Whisper large-v3 turbo `q5_0` and `q8_0` as multilingual options with clear size and quality tradeoffs.

#### Scenario: Saved Q5_1 selection exists after upgrade

- **WHEN** VoicePen starts after an earlier version saved `q5_1` as the selected transcription model
- **THEN** it shall select and persist the recommended `q5_0` model for future push-to-talk and Meeting transcription.

#### Scenario: Downloaded Q5_1 model exists after upgrade

- **WHEN** VoicePen starts with an app-managed `q5_1` model directory
- **THEN** it shall remove that retired model directory without removing `q5_0`, `q8_0`, saved recordings, or other user data.

#### Scenario: Downloaded Q5_1 cleanup fails

- **WHEN** VoicePen cannot remove an app-managed `q5_1` model directory during startup
- **THEN** it shall keep `q5_0` selected, continue startup, log the cleanup failure, and retry cleanup on a later launch.

#### Scenario: Shows model details

- **WHEN** VoicePen shows model details
- **THEN** it shall show whether the selected model is multilingual or English-only.

#### Scenario: Shows Recognition controls in Model settings

- **WHEN** VoicePen shows Recognition controls in Model settings
- **THEN** it shall expose each control's explanation through a question-mark help icon next to that control instead of using shared explanatory text below the controls; the Primary language explanation shall mention that choosing a single language can be faster than auto-detect.

#### Scenario: Shows Model settings

- **WHEN** VoicePen shows Model settings
- **THEN** it shall place supported Meeting-only controls in a Meeting features section, including transcript timecodes and Meeting diarization; these controls shall not be duplicated as availability-only rows.

#### Scenario: Shows Meeting feature controls

- **WHEN** VoicePen shows Meeting feature controls
- **THEN** the Meeting timecodes explanation shall describe adding timecodes without implementation-specific segment details, and the Meeting diarization explanation shall describe speaker labels from a separate local diarization model.

#### Scenario: Shows Model settings 2

- **WHEN** VoicePen shows Model settings
- **THEN** it shall avoid redundant bottom explanatory text once model details, actions, feature support, and per-control help are visible.

#### Scenario: Shows the tray menu

- **WHEN** VoicePen shows the tray menu
- **THEN** it shall expose a Recognition Language submenu backed by the same supported language options and persisted setting as Model settings; the selected language shall be visibly marked, and choosing an option shall update the global transcription language for future dictation and Meeting transcription.

#### Scenario: Whisper.cpp model is selected

- **WHEN** a Whisper.cpp model is selected
- **THEN** VoicePen shall require the validated selected weights for readiness without requiring, validating, compiling, or loading a Core ML ASR companion.

#### Scenario: Whisper.cpp runs on Apple Silicon

- **WHEN** Whisper.cpp runs on Apple Silicon
- **THEN** both ASR encoder and decoder shall use Metal, including when legacy Core ML encoder files remain installed, with packaged kernels discoverable from app and SwiftPM runtime bundles.

#### Scenario: Whisper.cpp model is installed by download

- **WHEN** a Whisper.cpp model is installed by download
- **THEN** VoicePen shall treat it as installed only after the full download set validates and a completed-download marker is written.

#### Scenario: Downloads a transcription model

- **WHEN** VoicePen downloads a Whisper model
- **THEN** every runtime model URL shall use the dedicated immutable GitHub model-assets release.

#### Scenario: Downloads a transcription model artifact

- **WHEN** VoicePen downloads a transcription model artifact
- **THEN** it shall validate the declared byte size and SHA-256 digest before writing the artifact completion marker.

#### Scenario: Downloaded transcription model artifact is an archive

- **WHEN** a downloaded transcription model artifact is an archive
- **THEN** VoicePen shall extract it into a temporary directory, validate its required contents, and install it atomically so an interrupted extraction cannot replace a working artifact with a partial one.

#### Scenario: Transcription request runs

- **WHEN** a transcription request runs
- **THEN** VoicePen shall route it to the backend that matches the selected model.

#### Scenario: Whisper.cpp decodes audio

- **WHEN** Whisper.cpp decodes audio
- **THEN** VoicePen shall use the default audio context and a conservative thread count of `min(4, processorCount - 2)`, floored at `1`.

#### Scenario: Model download starts

- **WHEN** a model download starts
- **THEN** VoicePen shall route it to the backend-specific downloader.

#### Scenario: Model download progress is known

- **WHEN** model download progress is known
- **THEN** VoicePen shall show the same progress visually in the Model settings progress bar instead of an indeterminate progress animation.

#### Scenario: Startup permissions are granted but the selected local ASR model is not installed

- **WHEN** startup permissions are granted but the selected local ASR model is not installed
- **THEN** VoicePen shall remain in the missing-model state instead of reporting Ready.

#### Scenario: Selected local ASR model is not installed

- **WHEN** the selected local ASR model is not installed
- **THEN** VoicePen shall not start push-to-talk dictation recording.

#### Scenario: Model download fails or is canceled before validation completes

- **WHEN** a model download fails or is canceled before validation completes
- **THEN** VoicePen shall keep the model missing, allow retry without manual deletion, and may reuse artifacts that were individually completed.

#### Scenario: Model download does not complete within the download timeout

- **WHEN** a model download does not complete within the download timeout
- **THEN** VoicePen shall cancel the download, leave the downloading state, keep the model retryable, and surface a timeout error.

#### Scenario: Route timestamps for supported local recognizers

- **WHEN** timestamps are requested for a bundled local recognizer other than Nemotron
- **THEN** VoicePen SHALL route the timestamp request through the selected backend.

#### Scenario: Proxy settings exist in the local environment settings file

- **WHEN** proxy settings exist in the local environment settings file
- **THEN** VoicePen shall use them for model downloads.

#### Scenario: Diagnostics are copied

- **WHEN** diagnostics are copied
- **THEN** VoicePen shall report installed state, language support, timestamp support, backend/source, version, size, required artifact status, and actual ASR encoder/decoder acceleration without treating a legacy Core ML companion as required or inferring execution from compiled-in features.

### Requirement: User can select a local decoding profile

VoicePen SHALL offer one global profile in Model settings under Recognition. Supported models use standard greedy or opt-in maximum-quality multi-candidate beam search for future dictation and Meeting requests. Changes SHALL leave the model selected and require no extra downloads. GigaAM shows fixed greedy RNN-T and preserves the preference for supported models.

#### Scenario: No decoding profile has been selected

- **WHEN** VoicePen has no valid saved decoding profile
- **THEN** it uses the standard greedy profile to preserve existing recognition latency and behavior

#### Scenario: User selects maximum quality

- **WHEN** the user selects the maximum-quality decoding profile for a model supporting beam search
- **THEN** future push-to-talk and Meeting transcription requests use beam-search decoding with the existing selected model, language, glossary, timestamp, and VAD options

#### Scenario: User selects standard decoding

- **WHEN** the user selects the standard decoding profile for a model supporting configurable decoding
- **THEN** future push-to-talk and Meeting transcription requests use the existing greedy decoding strategy

#### Scenario: Decoding profile changes during transcription

- **WHEN** the user changes the decoding profile while a transcription request is already prepared or decoding
- **THEN** the active request keeps its captured effective profile and the next prepared request resolves the new selection against its model capabilities

#### Scenario: Meeting VAD decoding retries without VAD

- **WHEN** a Meeting transcription attempt using a model with VAD decoding fails in its VAD decode and retries without VAD
- **THEN** the retry uses the same captured effective decoding profile

### Requirement: Decoding diagnostics identify the selected profile

VoicePen SHALL identify the captured effective local decoding profile in
transcription diagnostics and timing results so latency and recognition behavior
can be compared without recording transcript or audio content in logs. When
model capabilities constrain a saved preference, diagnostics SHALL distinguish
the saved preference from the effective decoding mode.

#### Scenario: Local transcription completes or fails

- **WHEN** a local transcription request starts and then completes or fails
- **THEN** its diagnostics identify the effective decoding mode and any saved profile preference that could not apply to the captured model

### Requirement: Existing Whisper weights migrate without another download

VoicePen SHALL reuse valid existing Whisper weights and completion state when switching to Metal-only ASR. Legacy Core ML ASR companions SHALL not affect readiness or execution. Unrelated model files and separate Meeting diarization assets SHALL remain intact.

#### Scenario: Valid Whisper weights exist without an encoder companion

- **WHEN** VoicePen starts with valid installed Whisper weights and no Core ML encoder
- **THEN** the selected model is installed and can prepare Metal ASR without another download or a change to the saved model selection

#### Scenario: Legacy encoder files remain beside the weights

- **WHEN** valid Whisper weights and legacy Core ML encoder files are both present
- **THEN** VoicePen uses the same weights through Metal ASR and leaves those legacy files and diarization assets untouched

#### Scenario: Whisper installation is new or incomplete

- **WHEN** the user installs Whisper or resumes an interrupted installation
- **THEN** the required download set contains the selected weights only, preserves verified-artifact reuse, and marks readiness only after required validation completes

### Requirement: Metal ASR availability is explicit

VoicePen SHALL surface Metal initialization failures rather than silently execute Whisper ASR on CPU or report the model ready without the required acceleration.

#### Scenario: Metal ASR cannot initialize

- **WHEN** the selected model's Metal encoder or decoder cannot initialize because the GPU or packaged kernels are unavailable
- **THEN** VoicePen reports an actionable initialization error and allows retry through the existing model-loading path without claiming successful CPU ASR as Metal execution

### Requirement: GigaAM effective timing capability is distinct from native timestamp output

VoicePen SHALL allow Meeting timecodes and speaker labeling with GigaAM using v4 native token timestamps, reporting token granularity without claiming direct word or segment output. Unsupported GigaAM decoding controls SHALL remain unavailable.

#### Scenario: GigaAM selected with saved Meeting timing preferences

- **WHEN** GigaAM is selected and Meeting timecodes or diarization are enabled
- **THEN** those preferences are effective for new Meeting recognition requests without enabling forced language, decoder prompting, beam search, or VAD

#### Scenario: GigaAM dictation without timing request

- **WHEN** push-to-talk dictation uses GigaAM without a timing request
- **THEN** it returns the same recognized text without additional alignment processing or speaker analysis

### Requirement: Bundled Whisper runtime upgrades preserve installed transcription features

VoicePen SHALL reuse valid installed supported Whisper weights and completion state across a bundled runtime upgrade. Transcription SHALL preserve Metal encoder and decoder execution, optional timestamps, and usable word confidence evidence. Execution diagnostics SHALL identify the bundled runtime version.

#### Scenario: Existing quantized model is used after a runtime upgrade

- **WHEN** a user with valid installed supported Q5 or Q8 Whisper weights transcribes after a bundled runtime upgrade, including an installation with legacy Core ML companions
- **THEN** VoicePen uses those weights with Metal encoder and decoder, returns transcription and confidence evidence, and reports the updated runtime identity without requiring another download

#### Scenario: Timestamped transcription uses the upgraded runtime

- **WHEN** a transcription request asks for timestamps using the upgraded bundled Whisper runtime
- **THEN** VoicePen returns timestamped segments and word confidence evidence from that runtime

#### Scenario: Other local ASR backend remains available

- **WHEN** Whisper and GigaAM are loaded in the same process after a Whisper runtime upgrade
- **THEN** both backends can transcribe with their own packaged runtime and confidence evidence

### Requirement: GigaAM reads the complete prepared audio input

GigaAM SHALL receive every sample in the prepared recording, including a final
short file-read buffer. File decoding SHALL continue until the declared input
frames have been read or an explicit read error is reported. The adapter SHALL
report the actual number of submitted samples and SHALL NOT treat a short
individual file read as the end of a complete recording.

#### Scenario: Prepared audio requires several partial reads

- **WHEN** the file reader returns fewer frames than requested while prepared audio remains
- **THEN** VoicePen continues reading and submits the complete ordered input once, including its final samples, without padding or another preprocessing pass

### Requirement: GigaAM is an optional selectable local model

VoicePen SHALL offer exactly one GigaAM model on supported Apple Silicon systems, GigaAM v4 E2E RNN-T. It SHALL persist its selection through shared settings, migrate saved 600M choices to v4 once, preserve unrelated selections, recommended Whisper, history and unrelated files, and require confirmed installation when v4 is missing.

#### Scenario: Select GigaAM in Model settings

- **WHEN** a user selects v4
- **THEN** the selector shows its actual installation state and future requests use only verified v4 weights, remaining blocked while missing

#### Scenario: Restart with a valid GigaAM selection

- **WHEN** VoicePen starts with v4 selected and no matching weights
- **THEN** it retains that choice and requires confirmed installation before recognition

#### Scenario: Upgrade from 600M

- **WHEN** active or remembered model choices refer to 600M and only legacy weights exist
- **THEN** those choices resolve to v4 across restarts without a second GigaAM option, automatic download, old marker reuse or premature deletion of old files

#### Scenario: Retire obsolete managed weights

- **WHEN** v4 installation has been verified and no legacy operation is active
- **THEN** VoicePen removes only managed 600M artifacts and retries interrupted cleanup safely on restart, preserving unknown files, other models and history

#### Scenario: Replacement is interrupted

- **WHEN** v4 installation fails, is canceled or remains unverified
- **THEN** old files are left untouched but cannot be selected, loaded or treated as a v4 installation

#### Scenario: Upgrade with an existing Whisper selection

- **WHEN** an installed Whisper or Nemotron model is selected on upgrade
- **THEN** that selection, its installation and Whisper recommendation remain unchanged

### Requirement: GigaAM installation uses verified model delivery

GigaAM SHALL reuse confirmed model downloads, proxies, progress, cancellation, timeout and retry. The distributable manifest SHALL pin a versioned VoicePen GitHub Releases URL, size and SHA-256. Readiness requires verification and atomic completion. Partial, canceled or corrupt downloads remain retryable without deleting other models. Deletion SHALL reject active use, release idle native resources and remove only managed GigaAM files.

#### Scenario: Install the selected GigaAM model

- **WHEN** a user confirms downloading the selected GigaAM model
- **THEN** VoicePen downloads through configured proxies, reports progress, verifies the size and SHA-256 of the GitHub asset without contacting Hugging Face, and marks only the completed installation as available for loading

#### Scenario: Reject an unexpected GigaAM source

- **WHEN** a bundled GigaAM entry points to another repository, host, release tag or file
- **THEN** VoicePen rejects the manifest before starting a download

#### Scenario: GigaAM download fails verification or is interrupted

- **WHEN** the download is canceled, times out, fails, or has the wrong size or digest
- **THEN** VoicePen leaves no ready partial installation, surfaces the appropriate outcome, and permits retry without changing another model's installation

#### Scenario: Delete GigaAM safely

- **WHEN** the user requests removal of GigaAM files
- **THEN** VoicePen prevents removal during active use or installation, releases an idle loaded GigaAM context before deletion, and leaves the selected model missing without removing Whisper or history

#### Scenario: Prepare and publish immutable GigaAM assets

- **WHEN** the GigaAM model assets are prepared for a separately authorized publication
- **THEN** the review plan identifies the exact model and license/provenance archive bytes, hashes and new release coordinates, and the publisher refuses to replace an existing release or its assets

#### Scenario: Published GigaAM assets fail readback

- **WHEN** either public asset cannot be downloaded with its declared size and digest
- **THEN** publication tooling does not emit a verified downloadable model entry or activate the bundled manifest, and readback can be retried without replacing published assets

### Requirement: GigaAM controls describe effective recognition capabilities

VoicePen SHALL expose automatic Russian and English recognition and greedy RNN-T for GigaAM. Forced language, beam search, decoder glossary prompts and VAD remain unavailable. Meeting timecodes and speaker labeling SHALL use timing from aligned tokens when available. Settings and tray language actions SHALL agree. VoicePen SHALL retain saved preferences, identify effective settings separately and omit unsupported native options.

#### Scenario: Select GigaAM with saved Whisper preferences

- **WHEN** GigaAM becomes selected while a fixed language, maximum-quality decoding, timecodes, or diarization preference is saved
- **THEN** VoicePen preserves those preferences, uses automatic Russian and English greedy RNN-T, applies supported Meeting timing preferences, and submits no unsupported native options

#### Scenario: Return to Whisper

- **WHEN** the user switches from GigaAM back to an installed Whisper model
- **THEN** the saved language, decoding profile, timecodes, and diarization preferences become effective again through their existing shared settings path

#### Scenario: Bundled model metadata disagrees with the runtime

- **WHEN** the GigaAM model identity, required capabilities, or package compatibility does not match the accepted installation
- **THEN** VoicePen reports an incompatible model or backend and does not mark the model ready or substitute another recognizer

### Requirement: GigaAM diagnostics identify actual local execution

GigaAM diagnostics SHALL identify the model and package versions, installation status, effective recognition settings, window policy, and actual stage placement. Required Metal failure SHALL surface as an error without CPU-encoder, Whisper, or cloud fallback. Routine logs SHALL contain no transcript or audio content.

#### Scenario: Copy diagnostics after GigaAM recognition

- **WHEN** the user copies model diagnostics after GigaAM runs
- **THEN** the report identifies the exact model/package, Metal encoder, actual RNN-T decoder placement, window policy, and effective greedy/automatic settings and timing capability

#### Scenario: GigaAM Metal resources are unavailable

- **WHEN** the required Metal device or packaged resources cannot execute GigaAM
- **THEN** VoicePen surfaces a retryable backend error without a successful fallback transcript or ready state

### Requirement: Nemotron English is an optional local recognizer

VoicePen SHALL offer Nemotron Speech English 0.6B in the persistent model selector, preserving valid selections, the recommended Whisper model, other installations and their preferences. Nemotron SHALL use English greedy RNNT without decoder glossary prompts, configurable decoding, VAD or timestamps.

#### Scenario: Select Nemotron with saved multilingual preferences

- **WHEN** the user selects Nemotron while another recognition language or decoding profile is saved
- **THEN** the model selection persists and future requests use English greedy RNNT while settings, tray actions and diagnostics show the effective capabilities without overwriting saved preferences

#### Scenario: Restart or switch away from Nemotron

- **WHEN** VoicePen restarts with a missing Nemotron installation or the user selects another recognizer
- **THEN** the missing Nemotron selection is retained until installation or the other recognizer's saved preferences become effective respectively

### Requirement: Nemotron installation uses verified immutable upstream files

Nemotron SHALL reuse confirmed proxy-aware downloads, progress, cancellation, timeout and retry. As an exception to GitHub-only delivery, pin an immutable Hugging Face revision, exact sizes and SHA-256 in the bundled manifest. Readiness requires a complete compatible installation. Failed, canceled or corrupt downloads remain retryable. Deletion SHALL reject active use, release idle resources and remove only managed Nemotron files.

#### Scenario: Install Nemotron

- **WHEN** the user confirms installing Nemotron
- **THEN** VoicePen verifies every required file and records the completed installation identity before reporting readiness

#### Scenario: Installation is partial or incompatible

- **WHEN** required files are missing, the installation identity differs, or a download fails verification or is canceled
- **THEN** VoicePen reports the model as missing or incompatible, permits retry and preserves other models

#### Scenario: Delete Nemotron

- **WHEN** deletion is requested while the model is idle or has an active prepared request
- **THEN** idle resources and managed files can be released, while active use prevents deletion

### Requirement: Nemotron finalizes with silent trailing context

Every Nemotron English workflow SHALL feed all original audio, then 2.24 seconds of synthetic silence before final decoding without waiting in real time. At any length, preserve source and saved recordings, duration and original sample count. Leave other recognizers unchanged. Check cancellation before and after added inference and provide a fresh session after success, failure or cancellation.

#### Scenario: Short speech needs final context

- **WHEN** an English word recording that previously decoded to blank is transcribed with Nemotron
- **THEN** the silent tail allows final decoding while all original samples are submitted and original file contents and sample counts remain unchanged

#### Scenario: Input ends at a chunk boundary

- **WHEN** Nemotron receives a recording ending exactly on its native chunk boundary
- **THEN** it still receives the full additional silent context before final decoding

#### Scenario: Silence or longer speech is transcribed

- **WHEN** Nemotron transcribes a silence-only recording or a known longer English recording
- **THEN** finalization keeps the silence result empty and preserves the longer recording's expected speech without repeating a trailing word

#### Scenario: Cancel and retry

- **WHEN** Nemotron transcription is canceled or fails during audio submission or finalization and another request follows
- **THEN** the canceled result is not returned and the subsequent request starts with a reset session and its own silent tail

### Requirement: Language selection can choose a compatible recognizer

Settings and tray SHALL expose the chosen language independently of decoding. Nemotron uses English only. GigaAM auto-detects supported languages including Russian and English. For every language, prefer the last compatible model used, then the current compatible model, installed recommendation, first compatible installation, compatible recommendation or first compatible option. Never auto-download or change other decoding preferences.

#### Scenario: Return to Russian from Nemotron

- **WHEN** the user previously selected an installed model for Russian, selects Nemotron, then chooses Russian from either shared language control
- **THEN** VoicePen restores the remembered Russian model and persists Russian as the selected language

#### Scenario: Restore English even when the Russian model supports English

- **WHEN** English was last used with Nemotron and Russian was last used with GigaAM, and the user switches from Russian to English and back
- **THEN** VoicePen restores Nemotron for English and GigaAM for Russian instead of retaining a multilingual model for both

#### Scenario: No model remembered for the language

- **WHEN** the user selects a language without a valid remembered model and the current model supports it
- **THEN** VoicePen keeps that model, persists the language choice and retains backend-specific effective decoding behavior

#### Scenario: Remembered model cannot be used

- **WHEN** the remembered model is absent from the model catalog or no longer supports the selected language
- **THEN** VoicePen follows the compatible fallback order without starting a download, and reports missing-model readiness if no compatible model is installed

#### Scenario: Last-used model files are missing

- **WHEN** the remembered compatible model is still available in the catalog but its files are not installed
- **THEN** VoicePen restores that model and shows missing-model readiness without downloading it or substituting another installed model

#### Scenario: System language or auto is selected

- **WHEN** System language or Auto-detect is selected with an incompatible model active
- **THEN** VoicePen selects a model supporting the resolved locale language or multilingual recognition respectively while retaining the chosen language option

#### Scenario: Selection changes during dictation

- **WHEN** a language or model change is requested during active dictation
- **THEN** the selection remains unchanged and the active request keeps its captured model and language

#### Scenario: Incompatible model is chosen explicitly

- **WHEN** the user selects an English-only model while Russian or Auto-detect is selected
- **THEN** VoicePen selects English, retains the outgoing Russian or Auto-detect model preference and leaves decoding profile preferences intact

### Requirement: Compatible Nemotron runtime upgrades preserve installed models

VoicePen SHALL retain the installed status of verified Nemotron English model assets across a compatible bundled runtime upgrade. Compatibility SHALL require the same model identity, revision and complete artifact list. An unrelated runtime identity or changed model assets SHALL remain incompatible.

#### Scenario: Previously installed compatible English model

- **WHEN** VoicePen upgrades its bundled Nemotron runtime and finds a completion marker from the explicitly compatible previous runtime with the same model revision and artifact list
- **THEN** the complete local installation remains available without another download and recognition uses the current bundled runtime

#### Scenario: Incompatible model or runtime identity

- **WHEN** an installation marker identifies an unrelated runtime, different model revision, changed artifact list or incomplete files
- **THEN** VoicePen reports the model as not installed and retains the existing confirmed installation workflow
