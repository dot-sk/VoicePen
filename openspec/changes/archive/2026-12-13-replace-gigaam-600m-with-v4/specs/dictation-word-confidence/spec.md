## REMOVED Requirements

### Requirement: GigaAM provides native dictation review evidence

**Reason**: The CTC symbol contract is specific to the removed 600M runtime.

**Migration**: Preserve stored hints and use the v4 token policy for new recordings.

### Requirement: GigaAM confidence upgrade reuses unchanged installed weights

**Reason**: The legacy confidence upgrade path only applies to the retired 600M package.

**Migration**: Require a verified v4 installation under the new identity.

## ADDED Requirements

### Requirement: GigaAM v4 provides native dictation review evidence

VoicePen SHALL derive review hints from valid normalized scores for emitted v4 RNN-T tokens during the original decode without requiring timestamps. It SHALL preserve text, token order and positions, distinguish absent evidence from low probability and use a v4-specific reviewed policy.

#### Scenario: GigaAM dictation produces valid token probabilities

- **WHEN** a complete word spans multiple pieces with valid scores and timestamps are disabled
- **THEN** VoicePen can review that word in Sessions without changing formatted text, selection, copying or insertion

#### Scenario: Repeated words and punctuation

- **WHEN** words recur around punctuation or a window boundary
- **THEN** each occurrence retains its own evidence and text range without CTC collapsing, scoring blanks or attaching punctuation to the wrong word

#### Scenario: GigaAM word scores use a different scale

- **WHEN** a GigaAM word receives a review hint
- **THEN** VoicePen applies the reviewed v4 policy and preserves that policy with stored hints instead of applying the Whisper threshold on reload

#### Scenario: GigaAM score metadata is unavailable or invalid

- **WHEN** native evidence is missing, non-finite, invalid, or cannot be aligned with the actual result text
- **THEN** VoicePen preserves the recognized text and suppresses unsupported hints without substituting zeros or invoking another recognizer
