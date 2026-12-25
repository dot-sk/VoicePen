## ADDED Requirements

### Requirement: Explain an absence of detected speech

VoicePen SHALL briefly explain a no-speech decision after dictation preparation without taking focus, changing microphone settings or inserting text.

#### Scenario: No speech detected in a completed dictation
- **WHEN** preprocessing rejects a sufficiently long recording for lack of speech
- **THEN** show a temporary microphone check hint identifying the input used for that attempt when its display name is available
- **AND** leave the target, clipboard and dictation history unchanged

#### Scenario: A later attempt supersedes the hint
- **WHEN** the user starts dictating again before the hint disappears
- **THEN** immediately show the new attempt and ignore the previous hide request
