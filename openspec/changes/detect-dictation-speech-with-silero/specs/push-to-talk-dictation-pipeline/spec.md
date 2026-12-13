## ADDED Requirements

### Requirement: Detect speech separately from trimming dictation

Dictation SHALL evaluate speech on the conditioned 16 kHz ASR signal using local Silero frame scores. A single score at or above 0.5 SHALL suffice. The detector SHALL NOT splice audio, alter archives or configure decoder VAD.

#### Scenario: Noise without speech

- **WHEN** a valid detector result has no qualifying frame, even on loud input
- **THEN** the existing empty dictation path runs without decoding or insertion

#### Scenario: Quiet or short speech

- **WHEN** speech is detected
- **THEN** VoicePen keeps the existing edge trim if available and otherwise passes the entire conditioned signal

#### Scenario: Unavailable detector

- **WHEN** model loading, format validation or scoring fails
- **THEN** the current energy rule decides presence and trimming, with no change to Meetings

#### Scenario: The file reader returns a partial buffer

- **WHEN** a capture WAV requires multiple reads
- **THEN** preprocessing evaluates all frames including the final partial buffer in order, or fails on premature end instead of silently shortening speech
