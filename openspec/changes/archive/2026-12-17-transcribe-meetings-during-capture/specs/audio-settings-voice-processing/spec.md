## ADDED Requirements

### Requirement: Continuous meeting recognition levels

For the incremental meeting path, VoicePen SHALL adapt each source independently using only available samples. Continuous processing replaces the complete-file gain analysis and offline effects for this path alone. The recording and batch or retry master SHALL remain unchanged.

#### Scenario: Late peaks and packet boundaries
- **WHEN** a later loud transient follows a quiet participant, or audio is delivered in different packet sizes
- **THEN** the same prefix produces identical output, gain does not reset at packet boundaries, and peak protection preserves the sample count and timeline

#### Scenario: Mixed participants and silence
- **WHEN** microphone and remote voices have different levels, overlap, pause or change loudness
- **THEN** both sources remain represented, silence stays silent and the mix remains bounded without hard clipping

#### Scenario: Leveling disabled or invalid input
- **WHEN** meeting voice leveling is disabled
- **THEN** the optional dynamics stage is bypassed while source balancing and mix headroom remain
- **AND** invalid samples or inconsistent coverage invalidate speculative recognition instead of damaging the saved recording
