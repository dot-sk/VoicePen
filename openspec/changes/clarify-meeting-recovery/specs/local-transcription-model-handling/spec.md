## ADDED Requirements

### Requirement: Model download bubble

VoicePen SHALL show live model transfer progress on the existing overlay.

#### Scenario: Transfer progress and preparation
- **WHEN** the downloader reports a known fraction
- **THEN** the bubble shows its percentage and progress
- **AND** unknown length, extraction, validation and local loading use indeterminate progress without a stale percentage
