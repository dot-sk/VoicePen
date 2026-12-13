## ADDED Requirements

### Requirement: Preserve actual automatic dictation routes

For routed dictations VoicePen SHALL retain actual model identity, effective ASR language and any accepted detector language in the existing local history record.

#### Scenario: A routed result is saved

- **WHEN** automatic routing finishes successfully
- **THEN** the single result records the actual backend model and effective language, distinguishing a detected language from decoder auto, and older metadata remains readable
