# Spec Delta

## ADDED Requirements

### Requirement: Runtime and processing cost

VoicePen SHALL show current model readiness and measured recognition cost.

#### Scenario: L1 Residency
- **WHEN** a model is selected, loaded, fails or is evicted
- **THEN** distinguish installed, selected, loading, ready in memory and cold or unavailable states from current runtime evidence without triggering a load by inspection

#### Scenario: L2 Comparable audio
- **WHEN** model measurements are displayed
- **THEN** show 60 times total recognition seconds divided by total paired positive audio seconds for that model and processing mode, separating streaming and reporting unavailable when no valid measurements exist
