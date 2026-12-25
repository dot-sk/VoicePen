# Audio Settings And Voice Processing Specification

## Purpose

VoicePen should make audio capture more reliable without asking users to
understand macOS audio routing or local transcription model behavior.

## Requirements

### Requirement: Audio Settings And Voice Processing

VoicePen SHALL provide audio controls for dictation boost, noise suppression, Meeting leveling and saved recordings. Dictation and Meeting microphones SHALL use input-only AUHAL with idle preparation and preserve playback volume, mute and routing. VoicePen SHALL apply bundled local RNNoise when enabled, leave Meeting system audio unchanged and shape dictation clarity with an 80 Hz low-cut, gentle low-mid reduction and loudness normalization before transcription.

#### Scenario: Shows settings

- **WHEN** VoicePen shows settings
- **THEN** it shall not include a dedicated Audio sidebar section.

#### Scenario: Shows the Settings screen

- **WHEN** VoicePen shows the Settings screen
- **THEN** it shall include audio controls for dictation microphone boost, dictation background noise suppression, Meeting voice leveling, saved dictation recordings, saved Meeting recordings, saved-audio storage limit, and opening the saved recordings folder.

#### Scenario: No audio settings have been saved

- **WHEN** no audio settings have been saved
- **THEN** VoicePen shall enable dictation microphone boost and Meeting voice leveling, and disable dictation background noise suppression by default while preserving saved choices.

#### Scenario: No saved-recordings settings have been saved

- **WHEN** no saved-recordings settings have been saved
- **THEN** VoicePen shall keep saved dictation recordings and saved Meeting recordings disabled by default.

#### Scenario: Saved recordings

- **WHEN** this capability applies
- **THEN** Saved recordings shall be scheduled asynchronously for dictation and Meeting Mode, copied byte-for-byte, keep the source file extension, use readable date/time/source filenames, and be pruned oldest-first across dictation and Meeting saved audio when the configured total size cap is exceeded.

#### Scenario: Saved dictation recordings

- **WHEN** this capability applies
- **THEN** Saved dictation recordings shall schedule one audio file per valid dictation attempt, using the transcription input file when preprocessing creates one and the original recording otherwise.

#### Scenario: Saved recording copy or pruning failures

- **WHEN** this capability applies
- **THEN** Saved recording copy or pruning failures shall be logged asynchronously and shall not change dictation transcription, insertion, retry, or history behavior, or Meeting transcription, retry, recovery audio, or history behavior.

#### Scenario: Saved recordings 2

- **WHEN** this capability applies
- **THEN** Saved recordings shall be stored under Application Support, not temporary audio storage, and stale temporary-audio cleanup shall not remove them.

#### Scenario: Dictation recording ends, is canceled, fails to start, times out, or fails during processing

- **WHEN** dictation recording ends, is canceled, fails to start, times out, or fails during processing
- **THEN** VoicePen shall attempt to restore the original input volume it changed.

#### Scenario: Dictation and Meeting microphone capture

- **WHEN** this capability applies
- **THEN** Dictation and Meeting microphone capture shall use input-only AUHAL with output disabled and must not call `setVoiceProcessingEnabled` or `VoiceProcessingIO`.

#### Scenario: Dictation idle prepare and start

- **WHEN** this capability applies
- **THEN** Dictation idle prepare and start shall use AUHAL input-only capture: `prepare()` shall create/configure/initialize capture units without starting, and `start()` must start capture.

#### Scenario: Selected input device exposes multiple input channels

- **WHEN** the selected input device exposes multiple input channels
- **THEN** VoicePen shall use the system mono routing for dictation and Meeting microphone audio without dynamically selecting physical inputs by signal level.

#### Scenario: Shall not apply microphone boost to Meeting Mode recordings

- **WHEN** this capability applies
- **THEN** VoicePen shall not apply microphone boost to Meeting Mode recordings.

#### Scenario: Shall apply bundled RNNoise suppression to push-to-talk microphone recordings before dictation preprocessing and to

- **WHEN** dictation background noise suppression is enabled
- **THEN** VoicePen shall apply bundled RNNoise suppression to push-to-talk microphone recordings before dictation preprocessing and to the Meeting microphone source before source mixing, while leaving Meeting system audio unchanged.

#### Scenario: Dictation background noise suppression is disabled

- **WHEN** dictation background noise suppression is disabled
- **THEN** VoicePen shall bypass RNNoise suppression for push-to-talk microphone recordings, preserving original microphone audio samples without neural noise reduction.

#### Scenario: Dictation acoustic clarity processing

- **WHEN** dictation audio is preprocessed for transcription
- **THEN** VoicePen shall apply acoustic clarity shaping (including 80 Hz high-pass filtering, 280 Hz low-mid de-muffling, and loudness normalization) to the dictation audio before silence trimming and local transcription, whether background noise suppression is enabled or disabled.

#### Scenario: RNNoise suppression

- **WHEN** this capability applies
- **THEN** RNNoise suppression shall preserve the microphone timeline and shall not use Voice Activity Detection to remove microphone samples that were not classified as speech.

#### Scenario: Meeting microphone RNNoise suppression

- **WHEN** this capability applies
- **THEN** Meeting microphone RNNoise suppression shall not overwrite raw captured microphone or retained recovery audio, and processing failures shall fall back to the original microphone samples.

#### Scenario: Dictation and Meeting capture

- **WHEN** this capability applies
- **THEN** Dictation and Meeting capture shall reuse one stateful PCM converter per source stream so consecutive callbacks do not discard resampler state or samples.

#### Scenario: Meeting microphone and system-audio callbacks

- **WHEN** this capability applies
- **THEN** Meeting microphone and system-audio callbacks shall preserve buffer order and write through the system asynchronous audio-file writer without synchronous file I/O in the realtime callback.

#### Scenario: Meeting source shutdown

- **WHEN** this capability applies
- **THEN** Meeting source shutdown shall drain accepted callback work, close the writer so pending audio is flushed, and reject a finalized source that is materially shorter than its capture timeline.

#### Scenario: Meeting mastering

- **WHEN** VoicePen prepares the complete master for batch processing or retry
- **THEN** Meeting mastering shall normalize microphone and system speech levels independently, preserve timeline offsets, reserve mix headroom, avoid hard clipping, and keep one gain across internal processing blocks.

#### Scenario: Meeting voice leveling is enabled

- **WHEN** Meeting voice leveling is enabled for batch processing or retry
- **THEN** VoicePen shall process the complete Meeting master through system dynamics and peak limiting before local transcription.

#### Scenario: Meeting voice leveling cannot be applied

- **WHEN** Meeting voice leveling cannot be applied during batch processing or retry
- **THEN** VoicePen shall continue transcription with the un-leveled master and log a diagnostic note rather than failing the meeting.

#### Scenario: Shall not change or overwrite raw temporary audio or retained recovery audio when applying

- **WHEN** this capability applies
- **THEN** VoicePen shall not change or overwrite raw temporary audio or retained recovery audio when applying Meeting voice leveling.

#### Scenario: Shall delete temporary voice-leveled master files after transcription succeeds or fails

- **WHEN** this capability applies
- **THEN** VoicePen shall delete temporary voice-leveled master files after transcription succeeds or fails.

#### Scenario: During Meeting recording, VoicePen

- **WHEN** this capability applies
- **THEN** During Meeting recording, VoicePen shall not change, mute, duck, restore, or call CoreAudio output-volume or output-mute APIs for the user's speaker or other output device.

### Requirement: RNNoise output stays within the supported audio range

VoicePen SHALL validate successful RNNoise microphone output before using it for
silence analysis, derived transcription-input audio, Meeting mastering, or local
transcription. When the output exceeds the supported full-scale range, VoicePen
SHALL uniformly attenuate the complete processed signal to leave headroom,
preserve relative sample amplitudes and sample count, and avoid hard clipping.
VoicePen MUST NOT amplify output that is already within the supported range.

#### Scenario: RNNoise output exceeds full scale

- **WHEN** successful RNNoise processing produces one or more finite samples outside the supported full-scale range
- **THEN** VoicePen uniformly attenuates the complete processed signal before downstream use so every sample is finite and within the supported range

#### Scenario: RNNoise output is already within full scale

- **WHEN** successful RNNoise processing produces only finite samples within the supported full-scale range
- **THEN** VoicePen passes the processed signal onward without changing its amplitude

#### Scenario: RNNoise output cannot be safely conditioned

- **WHEN** RNNoise output contains a non-finite sample or cannot be conditioned into the supported range
- **THEN** VoicePen treats noise suppression as failed, logs a diagnostic, and continues through the existing original-microphone fallback

#### Scenario: Meeting microphone noise suppression succeeds

- **WHEN** VoicePen applies RNNoise to a Meeting microphone source
- **THEN** it conditions only the processed microphone signal while leaving Meeting system audio, raw microphone capture, and retained recovery audio unchanged

#### Scenario: VoicePen conditions RNNoise output

- **WHEN** VoicePen accepts or attenuates successful RNNoise output
- **THEN** diagnostics identify the input peak, output peak, and whether attenuation was applied without logging audio content

### Requirement: Microphone suppression precedes transcription downsampling

With suppression enabled, the shared microphone source SHALL run RNNoise once at 48 kHz immediately after mono and rate adaptation, before any reduction to 16 kHz. It SHALL deliver the resulting 16 kHz mono signal to the meter and both modes, preserving timing before intentional trimming. Only originals, recovery and failure fallback may retain an unprocessed copy.

#### Scenario: Dictation captures at 48 kHz
- **WHEN** suppression is enabled and dictation receives 48 kHz microphone audio
- **THEN** RNNoise receives the original mono bandwidth and clarity processing, silence analysis and transcription receive the processed audio at 16 kHz

#### Scenario: Meeting captures at 48 kHz
- **WHEN** a Meeting processes a 48 kHz microphone alongside system audio with suppression enabled and available
- **THEN** only the microphone passes through RNNoise at original bandwidth and its processed 16 kHz signal retains its offset relative to system audio during mixing

#### Scenario: Another device rate or partial final frame
- **WHEN** either mode processes a different supported input rate or stops between RNNoise frame boundaries
- **THEN** the microphone signal reaches RNNoise at 48 kHz directly from its source rate and the 16 kHz result retains the captured duration without dropped tail audio or extra padding

#### Scenario: Preferred mono format is unavailable
- **WHEN** a supported input rejects the preferred mono Float32 format
- **THEN** VoicePen converts native PCM to one mono stream at the device rate before optional suppression and delivers 16 kHz mono in either mode

#### Scenario: The next recording uses a different input format
- **WHEN** a new recording starts with a different supported sample rate, channel layout or sample representation
- **THEN** both microphone paths use the newly negotiated format with no samples or processing state carried over from the previous recording

#### Scenario: Originals and recovery
- **WHEN** suppression succeeds and VoicePen saves originals or retains Meeting recovery audio
- **THEN** those 16 kHz recordings use unprocessed capture samples independently of the denoised result

#### Scenario: Suppression is bypassed or fails
- **WHEN** microphone suppression is disabled, the model is unavailable, or suppression fails during capture or finalization
- **THEN** the affected source continues through the original 16 kHz path without mixing partial suppression results into it

#### Scenario: Retry from a 16 kHz source
- **WHEN** retry has only an existing 16 kHz recording
- **THEN** the shared toggle controls file-based microphone suppression using that source without requiring additional capture data

#### Scenario: Capture is canceled
- **WHEN** recording is canceled with microphone processing pending
- **THEN** VoicePen discards pending suppression output and subsequent recordings start with independent processing state

### Requirement: One microphone suppression setting controls both modes

VoicePen SHALL expose a single microphone noise suppression toggle for dictation and Meeting, reuse the saved dictation choice, and default to off. Each recording or retry SHALL use the value at its start for the entire attempt. The toggle SHALL never apply RNNoise to system audio or a mixed master.

#### Scenario: Existing choice or fresh install
- **WHEN** VoicePen starts with a saved true or false value or no saved choice
- **THEN** both modes use the same saved value or off when absent, including after restart

#### Scenario: User changes suppression
- **WHEN** the user switches suppression on or off during an attempt
- **THEN** the current attempt keeps its initial choice and the next dictation, Meeting or retry uses the updated choice independently of Meeting voice leveling

### Requirement: Microphone capture readiness and recovery

VoicePen SHALL confirm microphone capture only after receiving a nonempty PCM buffer from the selected input. Startup and loss of PCM SHALL have bounded waits. A valid silent buffer SHALL count as data.

#### Scenario: A prepared device becomes stale
- **WHEN** selection, device availability or format changes between attempts, or macOS wakes from sleep
- **THEN** the next dictation or Meeting validates the current input and replaces stale capture state without substituting a different device for a missing manual selection

#### Scenario: Startup fails or never delivers PCM
- **WHEN** setup or start fails or no microphone frames arrive before the startup deadline
- **THEN** VoicePen reports the failure, releases the failed capture and permits a fresh start without restarting the app
- **AND** no pre-capture interval is saved as recorded audio

#### Scenario: Input is silent
- **WHEN** an active capture receives silent PCM
- **THEN** capture remains healthy

#### Scenario: Active input is lost
- **WHEN** the device disconnects or buffers stop beyond the capture deadline
- **THEN** VoicePen reports capture failure, stops the affected recording through the existing mode-specific failure path and prevents late callbacks from affecting the next attempt

#### Scenario: Capture diagnostics
- **WHEN** a capture attempt ends or fails
- **THEN** diagnostics distinguish startup, first PCM arrival, frame loss where detectable, and finalization, retaining available Core Audio error codes without audio content

### Requirement: Dictation duration follows recorded frames

VoicePen SHALL base dictation duration and minimum-length decisions on finalized microphone frames before intentional trimming, excluding startup and shutdown waits.

#### Scenario: A short recording follows slow startup
- **WHEN** startup and finalization take longer than the captured audio
- **THEN** the duration equals written mono frames divided by their sample rate and only that duration determines eligibility

#### Scenario: Release before microphone readiness
- **WHEN** push-to-talk is released before the first microphone buffer
- **THEN** the pending attempt stops safely without counting startup time, retaining a recording or transcribing later buffers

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
