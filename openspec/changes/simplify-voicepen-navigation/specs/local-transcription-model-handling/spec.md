# Spec Delta

## ADDED Requirements

### Requirement: Model choice and progressive disclosure
The model picker SHALL list available GigaAM and Nemotron choices before Whisper while preserving selected identity, availability, defaults and language routing.

#### Scenario: Open with Whisper selected
- **WHEN** a user opens Models with Whisper selected
- **THEN** Whisper stays selected and selectable, with GigaAM first and Nemotron second when both are available.

#### Scenario: Inspect a model
- **WHEN** a user opens Models
- **THEN** the name, languages, size, installation state, applicable actions, progress and actionable warnings are available with technical details initially collapsed.
- **AND** expanding details exposes identifiers, backend, version, acceleration, paths and diagnostics without changing recognition settings.
