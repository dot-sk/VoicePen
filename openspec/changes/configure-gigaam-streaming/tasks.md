## 1. Native build

- [x] 1.1 Promote the patch, isolate probe-only settings, verify two clean builds and run package regression checks for Reproducible standard runtime.
- [x] 1.2 Update package pins, check eligible and altered weights, trace isolation and offline execution for Ineligible weights and diagnostic isolation.

## 2. Default dictation

- [x] 2.1 Update pipeline tests and no-flag smoke for Standard launch, including live preview and one insertion. Retain fallback, short, silent and cancellation coverage for Unavailable or failed stream.
- [x] 2.2 Remove CLI and Debug eligibility gates and align active changes and launch documentation with ordinary builds.

## 3. Verification

- [x] 3.1 Run strict OpenSpec validation, make test and git diff --check.
- [x] 3.2 Build Debug and Release and exercise the bundled runtime without substitutions on public audio. Record limitations.

## Verification notes

- Two clean native packages matched byte-for-byte after mapping source paths. Package regression rejected damaged binaries and incompatible manifests. The verified Q8_0 streamed at 320 ms with diagnostic overrides ignored. A modified GGUF was rejected for streaming.
- The package matched the stored PyTorch reference on 11 inputs across three packet layouts, including all 632 token positions per layout. Previous offline results matched. Nemotron returned speech on the public English fixture.
- All 851 Swift tests and 16 native tooling tests passed. Standard Debug and Release embedded the same new framework. The SwiftPM Debug smoke client loaded each app's framework without substitution or streaming arguments. Public paced replay showed a draft and one insertion in all six runs. Both RNNoise paths produced identical final text with and without preview for their respective controls.
- This verifies the bundled libraries and test-field workflow. Physical hotkey delivery, external paste, manually labelled accuracy and distribution acceptance remain separate checks. No publication or changes to installed apps.
