# Spec Delta

## ADDED Requirements

### Requirement: Local replacement activity

VoicePen SHALL expose a local replacement count and last-use date per rule.

#### Scenario: D1 Count all replacements
- **WHEN** a rule changes several occurrences during dictation, meeting processing, preview or a repeated pass
- **THEN** count each actual substitution on each invocation, including previews and repeats, with no increment for unchanged matches

#### Scenario: D2 Show inactivity
- **WHEN** usage is read after restart
- **THEN** preserve totals and last-use dates by rule identity, mark rules inactive after 90 observed days without use and distinguish missing history from zero

#### Scenario: D3 Test a phrase
- **WHEN** a user applies the dictionary to sample text
- **THEN** display the normalized result and count, refresh usage and avoid saving the phrase as a dictation

#### Scenario: D4 Persistence failure
- **WHEN** usage storage is unavailable
- **THEN** keep the normalized output and expose unavailable statistics without retaining any sample text
