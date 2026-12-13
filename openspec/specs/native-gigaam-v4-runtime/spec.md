# Native GigaAM v4 Runtime Specification

## Purpose

Provide reproducible offline formatted Russian and English recognition for dictation and Meetings on supported Macs.

## Requirements

### Requirement: Verified local v4 execution

The native package SHALL run the accepted v4 E2E RNN-T profile with its matched tokenizer and a Metal encoder. It SHALL verify model, runtime and resource identity and expose only tested automatic Russian and English greedy decoding and token alignment capabilities.

#### Scenario: Load a verified package

- **WHEN** a clean supported Mac loads the pinned package and matching weights
- **THEN** a Swift client can transcribe mixed Russian and English speech offline with casing and punctuation and query actual execution placement without external inference dependencies

#### Scenario: Reject an incompatible request

- **WHEN** the tokenizer, weights, package or Metal resources are incompatible or a requested option is unsupported
- **THEN** the caller receives the corresponding failure without a successful fallback transcript

### Requirement: Preserve complete recordings and request isolation

The runtime SHALL preserve complete input coverage and utterance order across bounded windows and return source-relative token positions when requested. It SHALL distinguish silence, invalid input and cancellation.

#### Scenario: Cross a long recording boundary

- **WHEN** speech, repetitions or the final partial audio buffer cross a window boundary
- **THEN** recognition covers each retained span once with monotonic positions usable for Meeting timing and speaker attribution

#### Scenario: Invalid audio and silence

- **WHEN** the caller submits silence or malformed, empty, too short or non-finite audio
- **THEN** valid silence yields no speech and invalid input returns a validation failure

#### Scenario: Cancel and reuse

- **WHEN** a running transcription is canceled and a new request uses the loaded model
- **THEN** the first stops at a bounded checkpoint without publishing complete text and the next can finish independently

### Requirement: Compare precision candidates before release

Each shipping candidate SHALL have reproducible source and conversion provenance, reference parity checks and a complete private paired performance and quality report against 600M on identical prepared recordings.

#### Scenario: Measure candidate performance

- **WHEN** a candidate is evaluated for release
- **THEN** the report separates load, warm native wall time, compute stages, adapter cost and peak memory, records actual placement and identities, and compares transcript quality and formatted output to matched references

#### Scenario: Incomplete or regressing evidence

- **WHEN** inputs, repeats, backend evidence or provenance are missing or an unexplained quality, coverage or performance regression remains
- **THEN** the candidate stays unaccepted and the previous release remains reproducible
