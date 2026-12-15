## ADDED Requirements

### Requirement: Bundled incremental GigaAM runtime

The standard app package SHALL support incremental recognition on the existing verified GigaAM v4 Q8_0 with a fixed 320 ms context, preserving offline execution and excluding diagnostic trace and context overrides.

#### Scenario: Reproducible standard runtime
- **WHEN** the standard native package is rebuilt and used with the existing verified weights
- **THEN** a client can stream and finalize with the bundled library without replacing files, and offline recognition remains available

#### Scenario: Ineligible weights and diagnostic isolation
- **WHEN** the model digest differs or a diagnostic context or trace setting is supplied
- **THEN** changed weights cannot gain the GigaAM streaming exception and environment overrides cannot alter the app context or write traces
