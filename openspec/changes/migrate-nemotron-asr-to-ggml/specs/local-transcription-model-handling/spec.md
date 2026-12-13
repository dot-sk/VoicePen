## MODIFIED Requirements

### Requirement: Nemotron installation uses verified immutable upstream files

Nemotron English SHALL use a single versioned VoicePen GitHub Releases GGUF pinned by byte size and SHA-256. Installation SHALL reuse confirmed proxy-aware downloads, progress, cancellation, timeout and retry. Readiness requires atomic completion of a verified, compatible installation. Deletion SHALL reject active use, release idle resources and remove only managed English ASR files.

#### Scenario: Install Nemotron

- **WHEN** the user confirms installing Nemotron
- **THEN** VoicePen downloads the pinned artifact from GitHub without requiring Hugging Face access, verifies its size, digest and compatible identity, and records completion before reporting readiness

#### Scenario: Installation is partial or incompatible

- **WHEN** the file or completion record is missing or incompatible, verification fails, or transfer is interrupted, canceled or times out
- **THEN** no incomplete replacement becomes ready, retry remains available and previously complete installations survive

#### Scenario: Delete Nemotron

- **WHEN** deletion is requested during loading, prepared use, inference or idle time
- **THEN** active use blocks deletion and idle deletion releases resources and removes only managed English ASR assets, preserving speaker diarization and other models

## ADDED Requirements

### Requirement: Replace legacy English assets without changing user choices

VoicePen SHALL retain the logical Nemotron selection, remembered language choices and historical recognition metadata across the incompatible format change. A legacy Core ML installation alone SHALL require a confirmed replacement without automatic downloads, model substitution or destructive startup cleanup.

#### Scenario: Upgrade and decline replacement

- **WHEN** an existing user has selected or remembered Nemotron and only the previous English assets are installed
- **THEN** the choice persists, the model is unavailable, the normal missing-model flow applies and declining leaves the prior files intact without queued dictation

#### Scenario: Commit a verified replacement

- **WHEN** a confirmed replacement succeeds and VoicePen restarts
- **THEN** the same selection resolves to the new installation without another download, only superseded managed ASR assets are retired and earlier history retains its original model metadata

### Requirement: Nemotron English preserves complete offline input

VoicePen SHALL recognize all prepared English audio through the end of the recording before returning one final result, without the retired streaming adapter's trailing silent chunk. The first attempt SHALL submit the original prepared samples. Source and saved recordings, duration and original sample count SHALL remain unchanged. Other recognizers retain their existing behavior.

#### Scenario: Short words and boundary endings

- **WHEN** the short English regression words are transcribed at their original length or ending at a former streaming chunk boundary
- **THEN** the expected spoken value is present exactly once, including equivalent numeric formatting, and recovery context is excluded from original sample counts

#### Scenario: Silence and longer recordings

- **WHEN** silence or a longer English fixture with a known final phrase is processed
- **THEN** silence yields no text and speech includes its tail once without truncation, duplication or changes to the recording

#### Scenario: Cancel and retry offline

- **WHEN** submission or finalization fails or is canceled and another request follows
- **THEN** no canceled result reaches the caller and the next request begins with fresh decoder state

### Requirement: Publish verified Nemotron English assets

The distributable manifest SHALL use a versioned, non-latest VoicePen model release only after public verification of both the accepted GGUF and its redistribution notices. Publication SHALL preserve existing releases and the application update channel.

#### Scenario: Reject unsafe publication

- **WHEN** a tag is occupied, the release would become latest, acceptance or redistribution evidence is missing, or public readback differs in size or digest
- **THEN** publication or manifest promotion stops at the failing stage without overwriting existing assets or enabling an unverified download

#### Scenario: Promote verified assets

- **WHEN** both assets under the new version pass anonymous public byte and digest verification against the accepted plan
- **THEN** the distributable manifest can reference the exact versioned GitHub model URL and verified identity without changing the appcast or other model releases

## REMOVED Requirements

### Requirement: Nemotron finalizes with silent trailing context

**Reason**: The fixed silent tail compensated for the Core ML streaming adapter's final chunk behavior.
**Migration**: Use the complete offline input requirement and retain short-word, boundary, silence, tail and retry coverage.

### Requirement: Recover empty short English recognition conservatively

After an empty short Nemotron result, VoicePen SHALL permit at most one recovery attempt with bounded leading acoustic context when the original audio has sustained confident speech evidence. Quiet evidence MAY receive bounded amplification only on the detector copy. A successful recovery SHALL produce one final result with the original duration and sample count. Nonempty results and other recognizers SHALL not be retried.

#### Scenario: Recover speech at the recording boundary

- **WHEN** a short English input initially decodes to empty and its original audio provides sustained confident speech evidence
- **THEN** VoicePen makes at most one fresh-session attempt with leading context, retains the captured model and returns one final result without extra insertion or history

#### Scenario: Preserve conservative empty output

- **WHEN** the original audio lacks sustained confident speech evidence, the detector is unavailable, the input exceeds the recovery bound or the first result is nonempty
- **THEN** VoicePen keeps the first result without an additional ASR attempt

#### Scenario: Cancel or fail recovery

- **WHEN** cancellation, timeout or inference failure occurs while validating or decoding recovery
- **THEN** no late text is inserted, no other recognizer is invoked, original audio remains available and another request starts with fresh decoder state
