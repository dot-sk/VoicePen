## ADDED Requirements

### Requirement: Nemotron English is an optional local recognizer

VoicePen SHALL offer Nemotron Speech English 0.6B in the persistent model selector, preserving valid selections, the recommended Whisper model, other installations and their preferences. Nemotron SHALL use English greedy RNNT without decoder glossary prompts, configurable decoding, VAD or timestamps. This overrides the general bundled timestamp-capability clause for Nemotron.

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
