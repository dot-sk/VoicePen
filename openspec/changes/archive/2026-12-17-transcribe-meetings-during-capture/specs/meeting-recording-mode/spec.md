## ADDED Requirements

### Requirement: Recording remains available without transcription weights

VoicePen SHALL permit otherwise valid meeting capture without an installed speech recognizer and distinguish recording, transcription readiness and durable recovery in the meeting UI.

#### Scenario: Start without the selected model
- **WHEN** a meeting starts from Meetings or the menu with missing ASR weights
- **THEN** capture starts subject to existing consent and permissions, with an immediate nonblocking notice identifying the model and explaining that transcription can follow a later download
- **AND** recording state, source warnings, Stop and Cancel remain available without a forced download

#### Scenario: Model becomes available before Stop
- **WHEN** the selected recognizer is installed by Stop, including during recording
- **THEN** processing includes the meeting from its beginning without prompting for an installed model
- **AND** warmup, runtime failures and unavailable optional speaker models are distinguished from missing ASR weights

#### Scenario: Stop while the recognizer is missing
- **WHEN** manual or automatic Stop yields usable audio and the required ASR model is missing
- **THEN** VoicePen retains recovery audio for seven days from Stop independently of optional archiving, saves one meeting entry and ends active processing without waiting for installation
- **AND** after confirming persistence it surfaces the saved recording, actual local retry deadline, pending transcription, model name and actions to download and transcribe or defer, even when the main window was closed
- **AND** waiting alone never counts as a failed recording or partial transcript

#### Scenario: Saving fails
- **WHEN** recovery persistence or the history write fails
- **THEN** VoicePen reports the actual storage problem and whether audio remains available, preserves surviving sources for a save retry and withholds any unverified saved confirmation

#### Scenario: Reopen a recoverable meeting
- **WHEN** the user defers or reopens Meetings after relaunch
- **THEN** the row and detail distinguish saved audio from pending text, show actual recovery availability and offer the next valid action without an automatic download
- **AND** previously failed entries with usable recovery audio expose that availability and a retry path without guessing their historical failure cause

#### Scenario: Recovery becomes unavailable
- **WHEN** recovery audio expires, is deleted or becomes unreadable
- **THEN** VoicePen stops offering recovery from that copy and explains the reason on any remaining entry without promising recovery from an optional archive

### Requirement: Explicit download and transcription of one saved meeting

VoicePen SHALL bind a confirmed download-and-transcribe action to one meeting and one selected model. Other meetings SHALL remain untouched.

#### Scenario: Confirm and complete installation
- **WHEN** the user requests download and transcription for a saved meeting
- **THEN** VoicePen uses the shared confirmed download flow with progress and cancellation, joining an existing installation of the same model
- **AND** once verified and still eligible it automatically transcribes that meeting exactly once, updating the same entry and applying the normal successful recovery lifetime

#### Scenario: Download is interrupted
- **WHEN** confirmation is declined, download is cancelled, or installation or verification fails
- **THEN** the saved audio and original deadline remain, the entry explains how to continue and no transcription starts

#### Scenario: Continuation becomes stale
- **WHEN** the target is deleted, expires, the model changes, the app restarts or processing is busy before continuation
- **THEN** no stale completion starts work or recreates history, and a remaining eligible entry offers explicit transcription when available

#### Scenario: Use an already installed model
- **WHEN** a compatible selected model is ready after an unrelated installation or selection change
- **THEN** the user can explicitly transcribe the saved meeting with that model without downloading again or automatically processing other entries

### Requirement: Background recognition of the complete meeting timeline

VoicePen SHALL perform local recognition during eligible GigaAM v4 meeting capture, including default meeting settings. One continuous recognition session MAY consume the master incrementally and finalize at Stop. Whole-file rendering before ASR applies to the batch route. Both routes SHALL preserve the continuous timeline and requested processing semantics.

#### Scenario: Recognize while capture continues
- **WHEN** a ready supported GigaAM meeting receives microphone and system audio during capture
- **THEN** recognition advances before Stop on their synchronized timeline, respecting input processing, overlap, silence, leveling and source interruptions
- **AND** no provisional text is inserted, copied or committed as meeting history

#### Scenario: Complete the successful path
- **WHEN** manual or automatic Stop drains the last captured audio and streaming coverage is complete
- **THEN** VoicePen finishes only outstanding audio and final processing without re-recognizing the complete meeting
- **AND** it preserves first and last speech, chronological text, normalization, real timecodes, requested supported speaker attribution, metadata, recovery and no-speech rules with at most one final entry

#### Scenario: Preserve complete processing on fallback
- **WHEN** capture starts with an unsupported or cold model, options change, input coverage or timing is uncertain, or the stream fails or falls behind
- **THEN** capture continues independently and VoicePen discards incompatible work, processing the complete recording once after Stop if the model is available
- **AND** missing weights follow the saved-meeting path, and retries use the selected recognizer with the original complete audio

#### Scenario: Share resources with push-to-talk
- **WHEN** dictation starts during a long meeting or recognition is overloaded
- **THEN** capture writers continue independently, speculative memory stays bounded and dictation can proceed without waiting for meeting Stop

#### Scenario: Cancel or time out
- **WHEN** capture is cancelled or stopped processing is cancelled or times out
- **THEN** any late result is ignored, capture cancellation discards temporary audio without history, and processing cancellation or timeout preserves recoverable meeting audio

### Requirement: Preserve speech across pauses and speaker transitions

VoicePen SHALL keep one chronological meeting recognition request and preserve separate utterances across sustained pauses, including changes in language. A streaming decoder MAY refresh its context during a verified pause. It SHALL retain the full audio timeline and preserve aligned text exactly once without fixed-time splits.

#### Scenario: Another language follows silence
- **WHEN** a supported English phrase follows Russian speech across a sustained pause or the order is reversed
- **THEN** both utterances appear in order at their original offsets, including when speaker labels are disabled
- **AND** continuous speech, brief pauses and packet boundaries alone do not trigger a reset

#### Scenario: A weak boundary occurs among reliable speaker turns
- **WHEN** several supported speaker groups share one segment and a short ambiguous word overlaps their boundary
- **THEN** reliable groups retain their respective labels and the boundary word stays with its supported speaker without duplicating text or inventing a label for isolated silence
