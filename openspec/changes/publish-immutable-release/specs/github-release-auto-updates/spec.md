## ADDED Requirements

### Requirement: Complete immutable releases

VoicePen SHALL stage the signed application archive on a draft for the existing verified tag before publishing a GitHub release.

#### Scenario: Publish an immutable release
- **WHEN** the archive and signed appcast are ready
- **THEN** the workflow attaches the archive before publishing the draft and deploys the feed only after publication succeeds

#### Scenario: Archive upload fails
- **WHEN** the draft upload fails
- **THEN** the workflow stops before publishing the release or deploying its appcast
