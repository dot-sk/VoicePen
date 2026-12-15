## ADDED Requirements

### Requirement: Retired dictation appearance preferences

VoicePen SHALL use one shared dictation bubble appearance without exposing glass preferences in Settings.

#### Scenario: Load settings from a preview build
- **WHEN** stored settings contain experimental dictation finish or clarity values
- **THEN** VoicePen ignores those values and loads other preferences normally
- **AND** the same bubble appearance applies as on a fresh install
