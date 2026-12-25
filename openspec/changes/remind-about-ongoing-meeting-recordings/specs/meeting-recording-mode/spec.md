## ADDED Requirements

### Requirement: Early meeting recording reminder

VoicePen SHALL use local activity from the sources being recorded to offer a nonblocking check during live meeting capture. A reminder SHALL never end capture on its own or change the recording deadline.

#### Scenario: Quiet after a call
- **WHEN** either captured source reports 15 continuous minutes of quiet
- **THEN** one reminder appears even with the main window closed and notifications disabled
- **AND** it starts compact with recording status and live elapsed time, without sound, focus changes or meeting content

#### Scenario: Inspect the reminder
- **WHEN** the pointer enters the compact reminder
- **THEN** it expands to show the applicable reason and accessible Keep Recording and Stop actions
- **AND** moving between the reminder and its actions keeps it open, while leaving it collapses it without acknowledging the reminder
- **AND** clicking the compact reminder cannot stop capture

#### Scenario: Access actions without hovering
- **WHEN** the reminder is active and the user opens the status menu by keyboard
- **THEN** both actions are available for the same recording without hovering

#### Scenario: One side stays quiet
- **WHEN** the recorded microphone stays quiet for 15 minutes while other participants speak, or recorded system audio stays quiet for 15 minutes while the microphone picks up speech or café noise
- **THEN** the quiet side alone triggers the reminder, which identifies that side when expanded without asserting that the meeting ended

#### Scenario: System audio follows the recording filter
- **WHEN** music plays in an app excluded from the effective meeting capture
- **THEN** its playback cannot reset the system audio timer
- **AND** sustained playback included in the recording counts as system activity

#### Scenario: Conversation continues or resumes
- **WHEN** a captured source shows sustained activity
- **THEN** only its own quiet interval resets and the reminder clears only when no trigger remains
- **AND** alternating short quiet intervals across sources never add up to a reminder

#### Scenario: Unreliable readings
- **WHEN** a captured source has missing or stale levels
- **THEN** the gap breaks only its own quiet period and never counts as silence
- **AND** after 30 continuous minutes of unreliable readings on that source it qualifies for an elapsed-time reminder without a silence claim
- **AND** reliable readings reset that source’s fallback timer

#### Scenario: Overlapping triggers
- **WHEN** multiple sources qualify for a reminder
- **THEN** one panel reflects the currently quiet sources in preference to a timed fallback and updates in place as conditions change

#### Scenario: No response
- **WHEN** the user ignores a reminder while its condition persists
- **THEN** it stays available without repeat alerts and recording continues

#### Scenario: User continues
- **WHEN** the user selects Keep Recording
- **THEN** the reminder closes and early reminders are suppressed for 30 minutes
- **AND** a qualifying condition still present at expiry can prompt again

#### Scenario: User stops
- **WHEN** the user selects Stop Recording for the current capture
- **THEN** the reminder closes and the ordinary meeting stop and processing flow runs once

#### Scenario: Capture ends or changes
- **WHEN** recording stops, is canceled, fails or gives way to another session
- **THEN** the previous reminder and its timing state clear and late actions cannot affect another recording

#### Scenario: Limit takes priority
- **WHEN** the existing final warning becomes due
- **THEN** it replaces any early reminder even during suppression and no early reminder appears for the rest of that recording
- **AND** the existing automatic stop remains in effect
