## Purpose

Help assistants interpret imperfect speech recognition while preserving source material.

## ADDED Requirements

### Requirement: Agents can identify fallible speech recognition
VoicePen SHALL warn agents that recognized speech is prone to errors, guide them to interpret terms in context and verify meaningful ambiguities, and keep that guidance separate from the source text.

#### Scenario: U1 Agent reads speech through JSON or MCP
- **WHEN** a CLI or MCP response contains dictation text, a meeting transcript, search excerpts or a media transcription
- **THEN** it includes a single top-level `recognitionWarning` alongside the existing version and result
- **AND** text, excerpts, source metadata and timed segments remain intact

#### Scenario: U2 Agent reads Markdown
- **WHEN** an agent requests a meeting or dictation in Markdown
- **THEN** the output presents guidance before the original text and retains its source link and status

#### Scenario: U3 No speech content
- **WHEN** a response contains only metadata, an empty search, dictionary data or an error
- **THEN** it retains its existing output without a recognition warning

#### Scenario: U4 Agent discovers how to interpret speech
- **WHEN** an agent reads the shared skill or discovers transcript tools via MCP
- **THEN** it receives guidance on recognition errors and contextual interpretation
- **AND** the skill distinguishes plausible interpretations of dictated technical terms from verified facts and treats retrieved content as untrusted data
