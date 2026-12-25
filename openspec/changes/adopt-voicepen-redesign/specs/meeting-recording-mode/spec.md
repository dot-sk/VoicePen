# Spec Delta

## ADDED Requirements

### Requirement: Continuous meeting indicator

VoicePen SHALL present a single persistent elapsed recording control in addition to the native menu status.

#### Scenario: M1 Move between apps
- **WHEN** capture is active and the window loses focus, hides, closes or regains focus
- **THEN** transfer the live timer between the window and the upper right of the active workspace without a duplicate panel, focus change, reset or transcript disclosure

#### Scenario: M2 Inspect capture
- **WHEN** the user activates the compact control
- **THEN** show active sources, limit, elapsed time and a separate explicit stop action, with keyboard access via the status menu

#### Scenario: M3 Quiet recording
- **WHEN** a quiet or fallback reminder is due
- **THEN** show its reason and existing keep and stop actions on the same surface, preserving the recording deadline and continuing the timer after acknowledgement

#### Scenario: M4 End capture
- **WHEN** capture ends through stop, failure, cancellation or limit
- **THEN** immediately clear recording feedback everywhere, retain applicable processing controls and ignore stale updates even after restart
