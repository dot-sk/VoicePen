## ADDED Requirements

### Requirement: Conservative recovery of omitted dictation words
VoicePen SHALL permit bounded local recovery of short omissions inside a completed GigaAM dictation stream. It SHALL preserve the existing streaming context, preview, recording, metadata and downstream processing and SHALL NOT invent confidence for added words.

#### Scenario: Confirmed interior omission
- **WHEN** a gap between recognized tokens contains substantial speech and two distinct overlapping local decodes agree on a short insertion at the same unique pair of neighboring words
- **THEN** only the agreed words are inserted into the final text, retaining existing words, punctuation and valid confidence associations

#### Scenario: Insufficient evidence
- **WHEN** timing or speech evidence is missing, anchors are ambiguous, the windows are identical, or decodes disagree or fail
- **THEN** the original stream result remains usable without substitution or deletion

#### Scenario: Bounded scope and cancellation
- **WHEN** a recording exceeds recovery limits, a stream is canceled, or another recognition path is used
- **THEN** recovery work is bounded independently of duration, cancellation prevents publication and meeting, batch and other model recognition keep their existing behavior
