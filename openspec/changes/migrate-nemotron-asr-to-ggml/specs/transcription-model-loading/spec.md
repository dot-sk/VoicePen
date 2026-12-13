## ADDED Requirements

### Requirement: Verified English recognition on the shared native runtime

Nemotron English SHALL use the accepted local GGUF and compatible Metal runtime for offline English greedy recognition in dictation and Meetings. Diagnostics SHALL identify the actual model revision, runtime package and execution backend without recording audio or transcript content. Invalid assets, incompatible profiles and unavailable required acceleration SHALL fail explicitly without another recognizer or execution fallback.

#### Scenario: Recognize through the accepted English profile

- **WHEN** a prepared dictation or Meeting uses the verified Nemotron English profile
- **THEN** the result identifies that profile, the encoder runs on Metal and existing English-only capabilities apply even if the native runtime offers more options

#### Scenario: Fail closed on incompatible execution

- **WHEN** model identity, integrity, runtime compatibility, required capabilities or Metal execution cannot be established
- **THEN** the operation fails with a diagnosable error, produces no inserted text and does not invoke Core ML ASR, another model, cloud services or a CPU encoder

### Requirement: Shared native execution preserves recognizer identity

VoicePen SHALL isolate GigaAM and Nemotron loads by model revision, artifact and runtime identity across warmup, dictation and Meetings. Switching recognizers SHALL preserve active requests until completion, suppress stale readiness and release inactive resources after their final use.

#### Scenario: Switch during loading or inference

- **WHEN** the user switches between GigaAM and Nemotron while one profile is loading or serving a prepared request
- **THEN** neither profile can satisfy the other's load, the active request retains its model and capabilities, and only the current selection can become ready

#### Scenario: Return after cancellation or timeout

- **WHEN** a pending Nemotron requester stops waiting, another model is selected and Nemotron is requested again while its native load is still running
- **THEN** the returning requester rejoins the matching load, canceled work emits no output and unused resources can be released without invalidating the returning request

#### Scenario: Alternate recognizers in one process

- **WHEN** repeated GigaAM, Nemotron and Whisper requests execute in different orders in the same process
- **THEN** each uses its own decoder state, options, output and history metadata, and the same input retains its standalone result for the same profile

#### Scenario: Cancellation while native work blocks

- **WHEN** a synchronous model load or decode blocks on a system with limited worker threads
- **THEN** cancellation and queued requests can still make progress while the active native call retains its lease and execution slot until it returns
