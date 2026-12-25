# Spec Delta

## Purpose

Help people understand their dictation habits and compare time costs privately.

## ADDED Requirements

### Requirement: Personal activity report

VoicePen SHALL use countable local dictations and indicate measurement coverage separately from meeting usage.

#### Scenario: A1 Compare periods
- **WHEN** the report opens
- **THEN** compare words and dictations in the last 30 complete local days with the preceding 30, omit relative changes for zero baselines, and show active days, average duration, duration bands, peak hour and hourly words and counts

#### Scenario: A2 Calendar
- **WHEN** a user switches words and dictations or selects a day by pointer or keyboard
- **THEN** show 365 completed local days aligned to Mondays, both values for the selection, and distinguish missing or partial records from known empty days

#### Scenario: A3 Pace and latency
- **WHEN** paired measurements exist
- **THEN** show words per minute over recorded time including pauses, mean recording length and mean, median and 90th percentile from measured release-to-insertion-attempt delays without inferring successful paste

#### Scenario: A4 Calibrate
- **WHEN** the user finishes a timed typing sample accurately
- **THEN** offer the measured speed for confirmation, allow manual adjustment, and leave the previous speed unchanged on errors, invalid time or cancellation

#### Scenario: A5 Net time
- **WHEN** the typing rate or history changes
- **THEN** estimate manual time minus recording and measured delay over the same complete entries, show negative savings as extra time and report missing coverage without zero substitution

#### Scenario: A6 Weekly recap and record
- **WHEN** a local day or week rolls over
- **THEN** compare the last complete Monday–Sunday week with the preceding week and show today’s progress toward exceeding the prior best daily word total or a new record when reached

#### Scenario: A7 Private export
- **WHEN** the user requests an image
- **THEN** preview the 30-day aggregate snapshot with Listik, write a PNG only to a confirmed local destination, exclude transcript text, source names and paths, and permit retry after failure or cancellation

#### Scenario: A8 Sparse history
- **WHEN** no eligible observations exist
- **THEN** show an empty report or unavailable metrics without inventing performance, activity or savings

#### Scenario: A9 Break-even typing speed
- **WHEN** the user compares dictation with manual typing
- **THEN** show the typing speed at which typing the same words takes as long as recording plus measured waiting, using only the complete entries from the net estimate
- **AND** changing the typing baseline updates the time comparison while the break-even speed stays fixed for the same entries
- **AND** omit the comparison and break-even speed when no complete entries are available
