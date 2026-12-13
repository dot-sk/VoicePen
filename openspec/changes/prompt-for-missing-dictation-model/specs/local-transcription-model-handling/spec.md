## ADDED Requirements

### Requirement: Explain a missing model on push-to-talk

When a missing selected model blocks idle push-to-talk, VoicePen SHALL immediately bring forward one confirmation identifying the model, explaining that recording did not start and offering a download or cancellation. A blocked press SHALL never queue dictation.

#### Scenario: Cancel and retry

- **WHEN** a user presses the shortcut without the selected model and dismisses the prompt
- **THEN** the microphone stays idle, release has no effect, no download starts and the next press can prompt again

#### Scenario: Confirm the download

- **WHEN** the user confirms the prompt for the selected missing model
- **THEN** VoicePen starts the existing confirmed installation flow once and requires a fresh press to record after readiness

#### Scenario: Repeat while handling the request

- **WHEN** the shortcut is pressed again while confirmation or the download is active
- **THEN** VoicePen neither stacks prompts nor starts another download or recording
