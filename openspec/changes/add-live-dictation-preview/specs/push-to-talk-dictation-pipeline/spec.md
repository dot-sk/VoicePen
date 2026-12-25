## ADDED Requirements

### Requirement: Read-only live dictation preview

VoicePen SHALL automatically show transient feedback from the current eligible GigaAM push-to-talk stream in its recording overlay. Preview SHALL neither take input focus nor write to the target, clipboard, logs or history. It SHALL preserve the existing recognition and final delivery decisions.

#### Scenario: Streaming includes preview
- **WHEN** an eligible stream starts on ordinary launch
- **THEN** preview is active without a separate control or saved preference

#### Scenario: Recording without a draft
- **WHEN** no eligible stream is ready, or the stream has not produced text
- **THEN** the ordinary recording indicator remains available without a draft, extra model load or wait for preview

#### Scenario: The hypothesis evolves
- **WHEN** a streaming recording receives partial text, corrections, repeated results or an empty replacement
- **THEN** the overlay shows the latest readable ending without duplicate fragments, clears a withdrawn draft and retains microphone level feedback with elapsed time deferred until 30 seconds of capture and no editing
- **AND** duration is measured from actual capture

#### Scenario: Display falls behind
- **WHEN** partial updates arrive faster than the overlay can display them
- **THEN** superseded drafts may be skipped and preview delivery does not block audio capture, recognition or finalization

#### Scenario: Release and normal processing
- **WHEN** the user releases the hotkey after seeing a draft
- **THEN** preview ends immediately and only the ordinary final result can trigger commands, insertion or history, even if normalization or routing changes the entire text

#### Scenario: Preview or recognition becomes unavailable
- **WHEN** reading a draft fails or the stream fails or overflows during capture
- **THEN** stale text disappears, preview failure alone leaves recognition running and recognition failure retains the existing complete-recording fallback without inserting a draft

#### Scenario: Discard and restart
- **WHEN** capture fails, the attempt is cancelled, too short or rejected as silence, or another attempt starts
- **THEN** the old draft is cleared, late updates cannot restore it or overwrite a later overlay, and discarded attempts cause no insertion or successful history entry
