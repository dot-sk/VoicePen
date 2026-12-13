## ADDED Requirements

### Requirement: Opt in to per-dictation language routing

VoicePen SHALL permit explicit local development routing with an installed selected multilingual fallback. This SHALL be independent of the existing auto language setting. No automatic downloads, durable selection changes or delivery of unapproved detector assets are permitted.

#### Scenario: Recognize a confident language

- **WHEN** local detection confidently identifies Russian or English after capture
- **THEN** the current dictation uses the existing language selection order restricted to installed compatible models, with no preference writes

#### Scenario: Uncertain or unavailable detection

- **WHEN** audio is too short, a class is unsupported, the result is ambiguous or detection fails or times out
- **THEN** the selected multilingual fallback receives auto and the original ASR path executes once

#### Scenario: Manual behavior

- **WHEN** routing is disabled or the selected model lacks multilingual coverage
- **THEN** manual model selection, language, existing auto semantics and missing-model handling are unchanged

#### Scenario: Cancellation and isolation

- **WHEN** detection is cancelled or a later dictation starts
- **THEN** no cancelled decision can start recognition or change another request, and the original recording remains governed by existing archive settings
