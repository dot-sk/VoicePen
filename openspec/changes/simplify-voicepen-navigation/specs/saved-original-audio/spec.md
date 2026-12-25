# Spec Delta

## ADDED Requirements

### Requirement: Saved recording usage against the configured limit
Storage SHALL display the size of the recordings counted by retention alongside the limit without modifying files.

#### Scenario: Read current archive size
- **WHEN** Storage opens or reopens
- **THEN** usage includes saved dictations and meetings using the same scope and units as retention, including existing files when saving is disabled, and reports zero for an empty archive.

#### Scenario: Archive cannot be measured
- **WHEN** usage enumeration fails
- **THEN** usage is marked unavailable and the limit remains editable.
