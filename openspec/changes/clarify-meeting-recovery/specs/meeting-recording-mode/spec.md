## ADDED Requirements

### Requirement: Actionable meeting recovery

VoicePen SHALL present recovery for failed meetings without a transcript using current recording availability and model readiness.

#### Scenario: Recoverable empty meeting
- **WHEN** a pending or previously failed meeting has no transcript and readable unexpired audio
- **THEN** the user sees the retention deadline and a direct action to transcribe or download and transcribe with the selected model, without raw diagnostics or a copy editor

#### Scenario: Unavailable recovery or existing transcript
- **WHEN** recovery expires or files disappear
- **THEN** the empty meeting explains unavailability without an enabled retry, and any existing transcript remains readable

#### Scenario: Installation hands off to processing
- **WHEN** a meeting-specific download finishes verification and the request is still eligible
- **THEN** processing of that entry starts once before optional maintenance and is visibly distinguished from waiting
- **AND** unrelated downloads and invalidated requests never start processing
