# Tasks

## 1. Runtime refresh

- [x] 1.1 Verify the official archive digest and tag comparison, then document the exact source provenance.
- [x] 1.2 Update the binary package and native identity assertion, preserving automated coverage in WhisperMetalNativeTests and the existing GigaAM lifecycle tests.

## 2. Verification

- [x] 2.1 Run strict OpenSpec validation and make test.
- [x] 2.2 Build the app with an isolated derived-data directory.
- [x] 2.3 Compare native inference performance and quality against the previous runtime on identical models and inputs before publication.
