# Spec Delta

## ADDED Requirements

### Requirement: Reading and acting on saved transcripts

VoicePen SHALL support in-text search and row actions while preserving selection and read-only content.

#### Scenario: T1 Reading position
- **WHEN** the user toggles the dated library or inspector
- **THEN** preserve the current entry and reading position, expose a way back to each pane and focus the library on Command-F

#### Scenario: T2 Local find
- **WHEN** the user searches inside the open transcript
- **THEN** highlight matches there, navigate cyclically and report no matches without filtering saved entries or loading hidden texts

#### Scenario: T3 Row actions
- **WHEN** a dictation row is hovered, focused or opened by context menu
- **THEN** offer copy, insert again and confirmed delete for that row with keyboard equivalents, respecting text availability and leaving the row intact on cancellation

#### Scenario: T4 Add a correction
- **WHEN** a nonempty selection in a dictation is sent to the dictionary
- **THEN** prefill the recognized variant, validate the canonical spelling and conflicts, save only on confirmation and leave the original transcript untouched

#### Scenario: T5 Read a meeting with optional timing and speakers
- **WHEN** a focused meeting contains timecodes, speaker labels, both or plain paragraphs
- **THEN** distinguish the recorded turn information from the spoken text without inventing timestamps or speakers
- **AND** keep find offsets, selected copy and full copy faithful to the original transcript, including punctuation, line endings and Unicode.
