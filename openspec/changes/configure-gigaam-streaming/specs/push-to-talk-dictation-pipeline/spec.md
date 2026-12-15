## ADDED Requirements

### Requirement: Default streaming dictation with live preview

VoicePen SHALL automatically use incremental recognition and read-only live preview for eligible warm GigaAM v4 push-to-talk attempts on ordinary launches, with no switch or saved opt-in.

#### Scenario: Standard launch
- **WHEN** a user dictates with the ready supported GigaAM profile in Debug or Release
- **THEN** the existing stream consumes audio during capture and displays available drafts without writing them to the destination
- **AND** release clears the draft and only the complete final speech result can be inserted or saved

#### Scenario: Unavailable or failed stream
- **WHEN** the selected route is incompatible, the model is cold, or a stream fails or loses input
- **THEN** the complete recorded input remains available for ordinary transcription with the selected route and no duplicate insertion
- **AND** silent, short or cancelled attempts remain discarded
