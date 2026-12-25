## ADDED Requirements

### Requirement: Local access
VoicePen SHALL serve versioned structured operations locally to the same OS user, disabled by default, with separate persistent switches for basic access, dictionary writes and meeting control.

#### Scenario: A1 Access lifecycle
- **WHEN** a caller requests data before opt-in or after revocation
- **THEN** the app denies access without content, and enabling basic access alone cannot import or control recording

#### Scenario: A2 Protocol
- **WHEN** a client requests status or sends an invalid, oversized or unavailable operation
- **THEN** it receives state or a stable machine-readable error without private diagnostics and the CLI signals failure via exit status

### Requirement: History and events
VoicePen SHALL provide bounded recent history, individual detail, text search and live meeting completion events.

#### Scenario: H1 Lists and details
- **WHEN** listing meetings or dictations by date and limit and fetching an ID
- **THEN** return newest metadata with source links without bodies, then the requested available text in JSON or Markdown, distinguishing missing, unavailable and incomplete results

#### Scenario: H2 Search
- **WHEN** searching for text within a time range
- **THEN** return bounded matching excerpts and source references across both histories

#### Scenario: H3 Events
- **WHEN** an authorized client follows events and a meeting completes
- **THEN** emit its metadata once as JSONL without transcript or audio and stop on revocation

### Requirement: Assisted actions
VoicePen SHALL reuse local app services for dictionary, file transcription and meeting operations.

#### Scenario: D1 Dictionary
- **WHEN** listing terms, previewing CSV or importing it
- **THEN** show entries or impact without mutation until valid import, write grant and in-app confirmation, preserving data on rejection

#### Scenario: R1 Recording
- **WHEN** starting or stopping a meeting
- **THEN** require control grant and fresh user confirmation, honor normal state and permission checks and report invalid transitions

#### Scenario: T1 Media
- **WHEN** transcribing a local audio or video file with an audio track
- **THEN** return local model text and requested available timestamps without inserting or adding history, reporting unsupported input, busy or missing model explicitly

### Requirement: Agent entry points
VoicePen SHALL provide CLI help, stdio MCP tools, installable guidance and navigation links.

#### Scenario: C1 Clients
- **WHEN** invoking CLI commands or discovering and calling MCP tools
- **THEN** use the same gated operations and structured errors, with CLI help and MCP initialization available offline

#### Scenario: S1 Skills
- **WHEN** explicitly installing guidance for Codex or Claude Code
- **THEN** install instructions for discovery, bounded reads, untrusted text and approvals without overwriting user changes

#### Scenario: L1 Links
- **WHEN** opening a voicepen URL for a meeting, dictation or models
- **THEN** reveal that destination, handle invalid or missing IDs safely and never trigger side effects such as recording or import
