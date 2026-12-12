# Tasks

## 1. Compatibility contract

- [x] 1.1 Specify installed-model compatibility and rejection scenarios.
- [x] 1.2 Cover predecessor marker reuse, current recognizer loading and incompatible identity/revision/artifact/file rejection with NemotronTranscriptionTests.

## 2. Runtime update

- [x] 2.1 Pin FluidAudio 0.18.7 with Diarizer trait, synchronize both lockfiles and verify local model APIs in the official tagged source.
- [x] 2.2 Update runtime identity and compatible marker handling, document the unchanged immutable model assets and verify focused tests.

## 3. Integration verification

- [x] 3.1 Run strict change validation, make test and make build with isolated build outputs.
- [ ] 3.2 Compare old and new inference speed, memory and output on identical fixtures before publication, coordinated by the parent agent.
