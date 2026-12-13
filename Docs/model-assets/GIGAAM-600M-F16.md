# GigaAM F16 model publication review

Published with user authorization on 2026-10-19. Both public assets passed
complete byte-size and SHA-256 readback before the bundled entry was activated.

Release: https://github.com/dot-sk/VoicePen/releases/tag/model-assets-gigaam-600m-f16-v1

- Repository: `dot-sk/VoicePen`.
- New immutable tag: `model-assets-gigaam-600m-f16-v1`.
- Target commit: `4a8343646d25bf65174ce7d8b162681f9c1388cd`.
- Existing `model-assets-v1` assets and the application's latest release are
  preserved. The new release is explicitly non-latest.
- Before publication, read-only checks confirmed the target commit existed
  and the new tag/release was absent. The created release ID is `417433070`.

Exactly two uploaded assets:

| Asset | Bytes | SHA-256 |
|---|---:|---|
| `gigaam-600m-F16.gguf` | 1,172,222,176 | `06b1224edb7eb9b9b797c5d25539b6aa852e6a069fbfdce706760a3135e26cae` |
| `gigaam-600m-F16-notices.zip` | 13,262 | `96fad5236215500ca3e14c9059a49ada7f62dcdc77b5f8329c4ce05e36e98710` |

The deterministic ZIP contains the ten original license/provenance files from
the pinned native package, `MODEL_PROVENANCE.json` and `MODEL_SHA256SUMS`.
It includes source and derived-model MIT notices, both saved model cards,
transcribe.cpp/ggml/miniz/Silero notices, source/checkpoint revisions and hashes.
It contains no native executable, private audio or evaluation transcripts.
Canonical native manifest SHA:
`7738da1d56246941906071a4177dd5586dd02c5560df4d97eb6fee72b52626e8`.
That manifest retains its original unaccepted status; model-asset review does
not claim native framework/app distribution acceptance or macOS 15 runtime
verification.
The separate `host-local-acceptance.json` accepts the exact model artifact's
content, deterministic conversion, F16 stock25 quality and saved licenses.
Its SHA is
`f83c682dc7a37f2e1b8be461ab2925f72a0e8d479846e55871e4ba7917983b40`.
The publisher requires that matching model acceptance before creating a release;
`GIGAAM_MODEL_ACCEPTANCE_REPORT` may select its location. The native package's
separate distribution status does not authorize or block publication of these
model-only assets. User authorization is still required before `--publish`.

## Historical verification

The publication and readback described above were checked at the target commit.
The final readback verified both public files after publication by numeric release
ID. Current preparation and publication tooling targets [GigaAM v4](GIGAAM-V4.md).
