## ADDED Requirements

### Requirement: Unified push-to-talk recording feedback

VoicePen SHALL present microphone activity and any available live text together in one stationary, read-only recording overlay with elapsed time deferred until 30 seconds of actual capture. The overlay SHALL stay on the display selected at the initial press while that display remains available.

#### Scenario: Start with no caption
- **WHEN** a valid press starts a recording attempt
- **THEN** microphone feedback appears immediately without a timer or empty text panel and remains available through capture even if no live recognizer is ready
- **AND** recording duration is still measured from actual capture

#### Scenario: Delayed capture clock
- **WHEN** actual recording reaches 30 seconds, including silence or a recording without streaming
- **THEN** elapsed capture time appears at 00:30 and advances by whole seconds independently of caption revisions
- **AND** preparation, processing and previous attempts contribute no time

#### Scenario: Cancel a live attempt
- **WHEN** Escape cancels startup or an active capture
- **THEN** discard the draft and timer without insertion, collapse feedback or hide immediately with Reduce Motion, and prevent delayed dismissal from hiding a new attempt

#### Scenario: First words, pause and withdrawal
- **WHEN** readable text first arrives and the speaker pauses
- **THEN** the caption appears above the indicator and remains until replaced, withdrawn or the attempt ends
- **AND** an explicit empty replacement or loss of preview removes only the caption while capture continues

#### Scenario: Stable placement across displays
- **WHEN** the pointer crosses displays during startup or recording and captions appear, wrap or disappear
- **THEN** the indicator stays anchored on the original display without taking focus or intercepting clicks
- **AND** the next press selects the display under the pointer again

#### Scenario: Leave recording
- **WHEN** capture stops, fails or is cancelled
- **THEN** recording feedback clears, late revisions cannot affect the next attempt and processing retains its usual cancellation and error handling

#### Scenario: One surface through processing and completion
- **WHEN** a draft is cleared on release and processing, completion or error follows
- **THEN** the status SHALL occupy the same anchored bubble without a second panel, stale text or the recording indicator, even when the pointer has moved
- **AND** processing retains its progress and Cancel action, and a new press chooses the display again

#### Scenario: Standalone status
- **WHEN** model loading starts without a recording
- **THEN** VoicePen SHALL show one status bubble on the current pointer display without recording content

### Requirement: Faithful live caption revisions

VoicePen SHALL replace the displayed caption with the latest snapshot. It SHALL distinguish confirmed text from a provisional ending only when the source supplies that distinction. Display limits SHALL affect only the preview.

#### Scenario: Mutable hypothesis
- **WHEN** the recognizer supplies a single revisable string, repeats it or corrects multiple words
- **THEN** the entire visible hypothesis remains provisional with no duplicated or inferred confirmed prefix

#### Scenario: Adjacent fragments
- **WHEN** a snapshot supplies confirmed and provisional fragments or moves their boundary
- **THEN** both appear together with the supplied distinction, spacing and punctuation, including when the combined text is unchanged

#### Scenario: Long dictation
- **WHEN** the draft exceeds the two-line display
- **THEN** the newest readable ending stays visible, and the complete recognition result remains available for ordinary normalization, insertion and history
