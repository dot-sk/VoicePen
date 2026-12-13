## ADDED Requirements

### Requirement: Compatible Nemotron runtime upgrades preserve installed models

VoicePen SHALL retain the installed status of verified Nemotron English model assets across a compatible bundled runtime upgrade. Compatibility SHALL require the same model identity, revision and complete artifact list. An unrelated runtime identity or changed model assets SHALL remain incompatible.

#### Scenario: Previously installed compatible English model

- **WHEN** VoicePen upgrades its bundled Nemotron runtime and finds a completion marker from the explicitly compatible previous runtime with the same model revision and artifact list
- **THEN** the complete local installation remains available without another download and recognition uses the current bundled runtime

#### Scenario: Incompatible model or runtime identity

- **WHEN** an installation marker identifies an unrelated runtime, different model revision, changed artifact list or incomplete files
- **THEN** VoicePen reports the model as not installed and retains the existing confirmed installation workflow
