# GigaAM v4 E2E RNN-T model assets

VoicePen's v4 profile uses the Q8_0 conversion of the official
`ai-sage/GigaAM-v4` checkpoint at revision
`180301a192bb45bc2b2ca122e0d4aab24ffe7a96`. The app expects the
`voicepen-gigaam-v4-1` runtime package and model ID
`gigaam-v4-e2e-rnnt-q8_0`.

| Artifact | Bytes | SHA-256 |
|---|---:|---|
| `gigaam-v4-e2e-rnnt-Q8_0.gguf` | 255,076,352 | `debd6179b9948beba5c60c0944285e577f732610dd50dee1233884e4b46e3e29` |
| `gigaam-v4-e2e-rnnt-Q8_0-notices.zip` | 7,665 | `307c718112c7c881d2fdeb3830060d86160c2005d001c617736c8700671f3543` |

The bundled manifest uses the [VoicePen GitHub release](https://github.com/dot-sk/VoicePen/releases/tag/model-assets-gigaam-v4-e2e-rnnt-q8-0-v1). Installation verifies model size and SHA-256 without contacting Hugging Face. The local conversion matched the [upstream GGUF](https://huggingface.co/handy-computer/gigaam-v4-e2e-rnnt-gguf/resolve/442d9ac7b0e71f6db48ad8021600a51bf48509c8/gigaam-v4-e2e-rnnt-Q8_0.gguf) byte for byte.

On 2026-12-13 the model and notices were published with explicit approval before application acceptance, with GitHub release immutability disabled. Anonymous readback verified both files against the hashes above. The existing tag is occupied. Future publications require a fresh version and the standard checks below.

## Reproduce the original publication inputs

Prepare the assets in a new directory using the v4 runtime package:

```sh
assets=.local/asr-quality/gigaam-v4-publication-inputs
bash scripts/build-model-assets.sh --gigaam \
  .local/asr-quality/v4-probe/v4-Q8_0.gguf "$assets" Vendor/transcribe.spm/Artifacts
bash scripts/publish-model-assets.sh --gigaam "$assets" --dry-run
python3 -B Tools/GigaAMIntegration/check_publication.py "$assets" Vendor/transcribe.spm/Artifacts
```

The original plan named a non-latest release under `dot-sk/VoicePen` at
`model-assets-gigaam-v4-e2e-rnnt-q8-0-v1`. Its target commit comes from
the checkout's HEAD at preparation time. The two release assets are the GGUF
and a deterministic notices ZIP with the license files, source revisions, model
profile and SHA-256 recorded by the runtime package. The prepared manifest
entry carries a null download URL.

## Standard publication policy

Publication requires explicit release authorization and the reviewed v4 report
identified by `GIGAAM_MODEL_ACCEPTANCE_REPORT`. The publisher checks that the
report accepts the exact model SHA-256 and binds it to the runtime binary and
native package manifest. The repository must have immutable releases enabled. [GitHub REST API](https://docs.github.com/en/rest/repos/repos#check-if-immutable-releases-are-enabled-for-a-repository)

After separately authorized publication, `--verify-only` can repeat public
HTTPS readback against the plan. Both assets must pass full byte-size and
SHA-256 verification before the script emits the verified manifest entry and
receipt. Use that verified entry when switching the app to the first-party mirror.
