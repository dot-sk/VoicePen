## ADDED Requirements

### Requirement: Dictation feedback follows the active Space

VoicePen SHALL show dictation feedback on the active macOS Space of the selected display without activating VoicePen or moving its main window.

#### Scenario: Start on another desktop
- **WHEN** dictation starts with the main window on another Space
- **THEN** the microphone appears on the working Space and keyboard focus stays with the current app

#### Scenario: Switch during dictation
- **WHEN** the user switches Spaces during dictation
- **THEN** the same HUD and current draft follow on the selected display without taking focus

#### Scenario: Switch after dismissal
- **WHEN** a Space change occurs after dismissal begins
- **THEN** the HUD stays dismissed
