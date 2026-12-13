## ADDED Requirements

### Requirement: Nemotron recognizes complete recordings locally

After capture stops, VoicePen SHALL run selected English Nemotron locally through the packaged native runtime on all prepared audio including final partial buffers. Only the completed transcript enters normal normalization, insertion and history. Loading and inference SHALL keep app state responsive. Each request retains its captured model, serializes mutable recognition state and starts with fresh decoder state.

#### Scenario: Recognize a complete recording

- **WHEN** a valid recording uses the installed Nemotron model
- **THEN** all prepared audio, including the final tail, contributes to one final English transcription and the existing workflow normalizes, inserts and records that result with the captured model identity

#### Scenario: Capture is still active

- **WHEN** the user records dictation with Nemotron selected
- **THEN** VoicePen performs no partial transcription display or incremental text insertion

#### Scenario: Requests overlap or selection changes

- **WHEN** model loading or recognition overlaps another request or the selected model changes
- **THEN** requests share compatible loading, retain the captured runtime safely and execute with isolated decoder state

#### Scenario: Recognition is canceled or fails

- **WHEN** Nemotron recognition is canceled, times out or fails
- **THEN** VoicePen emits no late transcript or partial insertion, releases the operation safely and permits another request without silently substituting another recognizer
