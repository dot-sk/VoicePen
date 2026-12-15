## ADDED Requirements

### Requirement: Isolated GigaAM streaming evaluation

The experimental native runtime SHALL recognize mono 16 kHz Float32 incrementally with bounded acoustic history and continuous greedy decoder state on the verified v4 E2E Q8_0. Offline execution SHALL remain available.

#### Scenario: Model eligibility
- **WHEN** a model lacks streaming metadata support
- **THEN** only the pinned GigaAM profile and digest qualify for the experimental exception

#### Scenario: Packet independence
- **WHEN** identical speech arrives in different packet sizes at a fixed context
- **THEN** the runtime emits diagnostic text before EOF on sustained speech and preserves final tokens without replaying the utterance

#### Scenario: Tail and silence
- **WHEN** a stream ends on or between block boundaries
- **THEN** only valid frames contribute once, silence yields no speech and a second finish publishes nothing

#### Scenario: Isolated requests
- **WHEN** streams are interleaved, cancelled, reset or switched between models
- **THEN** a cancelled request cannot complete and each fresh stream behaves like an independent run

#### Scenario: Paired evaluation
- **WHEN** the prototype is evaluated
- **THEN** local checks compare features, frames, tokens and text against matched PyTorch, retain a batch control, measure paced replay and distinguish confirmed references from model agreement
