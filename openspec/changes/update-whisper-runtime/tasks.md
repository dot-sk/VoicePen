# Tasks

## 1. Runtime refresh

- [ ] 1.1 Verify the official archive digest and tag comparison, then document the exact source provenance.
- [ ] 1.2 Update the binary package and native identity assertion, preserving automated coverage in WhisperMetalNativeTests and the existing GigaAM lifecycle tests.

## 2. Verification

- [ ] 2.1 Run strict OpenSpec validation and make test.
- [ ] 2.2 Build the app with an isolated derived-data directory.
- [ ] 2.3 Compare native inference performance and quality against the previous runtime on identical models and inputs before publication.
