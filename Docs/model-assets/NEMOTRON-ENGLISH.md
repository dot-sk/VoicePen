# Nemotron English GGUF model assets

The published model is Q8_0 from the NVIDIA Nemotron Speech Streaming EN 0.6B conversion at revision `7df420cc3fb915a3b334560dac712af44fc41ef5`. The conversion card identifies the source NVIDIA checkpoint as `ef3bf40`. The shared native package stays `voicepen-gigaam-v4-1`, with runtime and package digests recorded in the prepared plan.

| Artifact | Bytes | SHA-256 |
|---|---|---|
| `nemotron-speech-streaming-en-0.6b-Q8_0.gguf` | 729650176 | `90d8c89714cd31efc88be62a40c6b2bea57e0cc2063af1ffe2c28f1a228ca110` |
| `nemotron-speech-streaming-en-0.6b-Q8_0-notices.zip` | 8414 | `dd1e56842d1c1062c23894584758759892793846c29266928d16da52b322cd82` |

[Release 480500782](https://github.com/dot-sk/VoicePen/releases/tag/model-assets-nemotron-speech-streaming-en-0-6b-q8-0-v1) targets `b43357f0cfee12ca23d765c8040df48e36b5fef7` as an asset tag. The application source changes are separate. [Release acceptance](nemotron-english-acceptance.json) binds the weights to the packaged native runtime. Repository release immutability was enabled before publishing. GitHub reported this release immutable and both digests matched. Full anonymous downloads matched both lengths and SHA-256 values before promotion and again with --verify-only after promotion. Latest stayed at v1.13.2 (422312811) and the appcast was byte-identical.

The logical ID `nemotron-speech-english-0.6b` stays unchanged. Its incompatible GGUF revision requires one confirmed replacement of the earlier Core ML installation. Promotion requires a verified public download URL. A verified local GGUF and its current installation marker can be used without a network download. The previous Core ML files alone do not establish readiness. Failed downloads preserve prior complete files. A journal restores an interrupted commit before readiness on a later process start or before retry in the current process. The application removes only known managed English files after commit and leaves unknown files and speaker diarization assets intact.

## Prepare locally

```sh
assets=.local/nemotron-model-assets
bash scripts/build-model-assets.sh --nemotron \
  /path/to/nemotron-speech-streaming-en-0.6b-Q8_0.gguf "$assets" Vendor/transcribe.spm/Artifacts
bash scripts/publish-model-assets.sh --nemotron "$assets" --dry-run
python3 -B Tools/GigaAMIntegration/check_publication.py "$assets" Vendor/transcribe.spm/Artifacts --nemotron
```

The application bundles Nemotron-License.txt and Nemotron-Notice.txt for users of the direct model download. The deterministic notices ZIP uses the same files and includes NVIDIA model terms, required attribution, model and conversion provenance, the model digest, and the separately licensed runtime notices. NVIDIA permits redistribution subject to its conditions, including an agreement copy and attribution. See [the authoritative license](https://www.nvidia.com/en-us/agreements/enterprise-software/nvidia-open-model-license/) and [the pinned conversion](https://huggingface.co/handy-computer/nemotron-speech-streaming-en-0.6b-gguf/tree/7df420cc3fb915a3b334560dac712af44fc41ef5). The release process must complete the documented redistribution review.

## Publication procedure for future revisions

The immutable non-latest release is at `dot-sk/VoicePen`, tag `model-assets-nemotron-speech-streaming-en-0-6b-q8-0-v1`. Use a fresh tag and update the pinned identities for a new revision. The publisher refuses existing tags or releases, requires immutable releases to be enabled and requires a reviewed acceptance JSON bound to `modelSHA256`, `runtimeSHA256` and `nativePackageManifestSHA256`, with `accepted` true. Acceptance must include the fixed public corpus quality comparison and repeated-load improvement from the change design. Publication is a separate authorized operation. No settings are changed by the publisher.

```sh
NEMOTRON_MODEL_ACCEPTANCE_REPORT=/path/to/reviewed-acceptance.json \
  bash scripts/publish-model-assets.sh --nemotron "$assets" --publish
bash scripts/publish-model-assets.sh --nemotron "$assets" --verify-only
```

Only after full anonymous byte-size and SHA-256 readback of both the model and notices may `verified-model-manifest-entry.json` replace the bundled Nemotron entry. The appcast, latest application release and existing model tags remain intact. Downgrading to a Core ML app after migration may require a confirmed reinstall of the old weights. Model assets and private acceptance audio stay outside Git.
