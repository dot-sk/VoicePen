## ADDED Requirements

### Requirement: Nemotron live dictation

VoicePen SHALL extend incremental push-to-talk recognition and read-only overlay preview to warm Nemotron English by default.

#### Scenario: Warm English dictation
- **WHEN** Nemotron produces partial text during capture
- **THEN** the overlay displays the latest draft and only the complete matching final result proceeds as English dictation

#### Scenario: Blank or unavailable stream
- **WHEN** Nemotron is cold or streaming returns blank text for accepted speech
- **THEN** the complete recording remains available for batch transcription including normal short-command recovery
