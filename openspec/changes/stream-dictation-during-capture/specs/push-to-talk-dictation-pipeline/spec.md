## ADDED Requirements

### Requirement: Incremental recognition during push-to-talk

VoicePen SHALL use local incremental recognition by default only for eligible GigaAM v4 dictation while preserving the original recording and the batch fallback.

#### Scenario: Eligible recording
- **WHEN** a supported GigaAM model is ready and the user holds push-to-talk
- **THEN** recognition consumes ordered mono 16 kHz samples during capture, downstream of optional RNNoise, without waiting for inference on the capture callback

#### Scenario: Complete speech
- **WHEN** capture ends with speech and the stream is complete
- **THEN** the tail contributes once and only the final result proceeds through ordinary normalization, insertion and history with the actual model and language

#### Scenario: Unsupported or incomplete stream
- **WHEN** streaming is unavailable, routing is incompatible, packets are missing, the queue overflows or recognition fails
- **THEN** the complete recorded input remains available to the normal batch route

#### Scenario: Silence and cancellation
- **WHEN** the attempt is too short, silent or cancelled
- **THEN** the stream is discarded without insertion or fallback and a subsequent attempt starts independently
