# Spec Delta

## ADDED Requirements

### Requirement: Elapsed recording time in the status menu
The native status menu SHALL report elapsed recording duration at opening while recording.

#### Scenario: Reopen during recording
- **WHEN** the menu reopens during a recording, including after an hour
- **THEN** the duration reflects the active recording at that opening and existing controls and reminders remain available.

#### Scenario: Recording ended
- **WHEN** the menu opens during processing or idle
- **THEN** it omits the prior recording duration.
