## MODIFIED Requirements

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

### Requirement: GigaAM effective timing capability is distinct from native timestamp output

VoicePen SHALL allow Meeting timecodes and speaker labeling with GigaAM using v4 native token timestamps, reporting token granularity without claiming direct word or segment output. Unsupported GigaAM decoding controls SHALL remain unavailable.

#### Scenario: GigaAM selected with saved Meeting timing preferences

- **WHEN** GigaAM is selected and Meeting timecodes or diarization are enabled
- **THEN** those preferences are effective for new Meeting recognition requests without enabling forced language, decoder prompting, beam search, or VAD

#### Scenario: GigaAM dictation without timing request

- **WHEN** push-to-talk dictation uses GigaAM without a timing request
- **THEN** it returns the same recognized text without additional alignment processing or speaker analysis
