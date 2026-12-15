## ADDED Requirements

### Requirement: Independent appcast deployment retry

A maintainer SHALL be able to retry deployment of a retained release feed from main without creating another GitHub release or signing another package.

#### Scenario: Recover a failed Pages deployment
- **WHEN** a maintainer selects the latest published application's tagged release run with a single retained Pages artifact
- **THEN** the workflow deploys that artifact and reports the deployment outcome

#### Scenario: Reject invalid sources
- **WHEN** the run is unrelated, outdated, or lacks a unique retained Pages artifact
- **THEN** the workflow stops before deployment
