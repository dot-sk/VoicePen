# GigaAM v4 paired native benchmark

Run from the VoicePen root on Apple Silicon with Xcode, uv, the prepared 600M XCFramework and its installed F16 model. The same existing Vendor/transcribe-native/tests/client.c is linked separately against each runtime. Set BASELINE_ARTIFACTS to the absolute path of Vendor/transcribe.spm/Artifacts from the pre-migration revision b920ea05a5ad28116c4452ad929e12b1de3b2860. Without it preparation only converts v4. Do not copy the old runtime into the application.

## Run

```sh
R=openspec/changes/archive/2026-12-13-replace-gigaam-600m-with-v4/research
P=.local/asr-quality/v4-probe
# Fresh workspace only. Skip when the probe already exists.
sh "$R/prepare.sh"
```

Preparation downloads pinned official weights and transcribe.cpp sources, checks inputs, converts the E2E head, and builds both clients. No app installation or settings change. To rebuild clients alone use `sh "$R/build-clients.sh"`.

```sh
R=openspec/changes/archive/2026-12-13-replace-gigaam-600m-with-v4/research
P=.local/asr-quality/v4-probe
uv run --no-project --python 3.13 --with soundfile==0.14.0 --with jiwer==4.0.0 python -B "$R/test_perftest.py"
uv run --no-project --python 3.13 --with soundfile==0.14.0 --with jiwer==4.0.0 python "$R/perftest.py" --public --output "$P/public-1"
```

For the frozen 27 recordings substitute the following command. Set DATASET to the original dataset.json. Use --baseline to override the default installed GGUF location. Every run requires a fresh output directory.

```sh
uv run --no-project --python 3.13 --with soundfile==0.14.0 --with jiwer==4.0.0 python "$R/perftest.py" --dataset "${DATASET:?Set DATASET}" --output "$P/frozen-1"
```

The frozen mode verifies the manifest, audio and archived scoring policies, then reports micro WER/CER for base, aliases and both hesitation-filtered variants. Public mode measures speed only. Keep logs, process records, runs.jsonl and report.json private. Raw text and token IDs are in runs.jsonl. Inspect formatting separately. A failed or partial run produces no final report.

## Public run on Apple M1 Max, macOS 27.2.1

Each cell is median warm native wall time in ms. One process per file and variant, one excluded warmup, three timed calls, four threads, identical 16 kHz mono float samples. Rotate model order by recording. The runtime reported MTL0 for every call group. Throughput divides total audio duration by the sum of per-file medians.

| Public sample | Audio s | 600M F16 | v4 F16 | v4 Q8_0 |
| --- | ---: | ---: | ---: | ---: |
| ru | 4.50 | 43.97 | 22.97 | 24.64 |
| ru-short | 10.98 | 82.90 | 40.57 | 42.87 |
| ru-long | 33.84 | 254.58 | 109.26 | 111.91 |
| jfk | 11.00 | 82.70 | 38.57 | 40.21 |
| dots | 35.33 | 264.06 | 117.11 | 120.58 |
| Throughput vs real time | | 131.35× | 291.19× | 281.16× |

All 45 timed calls completed. The two v4 variants emitted identical text across all five files, including formatting. F16 was slightly faster in this run. Q8_0 reduced weights from 479 MB to 255 MB. The baseline runtime SHA-256 was a5d910bb9132090474b49f554a84cd179cf117dcb70576da1606106a0a97f1c9.

The C client reports input length, model backend, phase times, process load time and peak RSS. These cannot prove retained-frame coverage, graph placement, cold disk performance or total GPU memory. File mapping differs across builds. Release checks still require instrumented coverage, official reference parity, the frozen corpus, the production Swift adapter and a packaged build. Do not compare these native times directly with historic Swift adapter medians.

## Swift adapter and reference parity

Run after the public benchmark from the repository root. The upstream Python environment is only for the official reference. Set P to an absolute path for the Swift test.

```sh
P="$PWD/.local/asr-quality/v4-probe"
S="$P/transcribe.cpp-1690f28829bb5690de013b5b9b9d1c387b373209"
R=openspec/changes/archive/2026-12-13-replace-gigaam-600m-with-v4/research
uv sync --project "$S/scripts/envs/gigaam-v4" --frozen --python 3.12
"$S/scripts/envs/gigaam-v4/.venv/bin/python" "$R/reference.py" > "$P/reference.jsonl"
cp "$R/public.json" "$S/samples/public.json"
jq '.compatibleModels[] | select(.backend == "gigaAM")' VoicePen/Resources/model-manifest.json > "$P/entry.json"
VOICEPEN_GIGAAM_PUBLIC_DATASET="$S/samples/public.json" VOICEPEN_GIGAAM_MODEL="$P/v4-Q8_0.gguf" \
VOICEPEN_GIGAAM_MODEL_ENTRY="$P/entry.json" VOICEPEN_GIGAAM_OUTPUT="$P/adapter.json" \
make test TEST_FILTER=productionAdapterRunsPublicV4Samples
python3 "$R/check_public.py"
```

With the packaged v4 runtime, the Swift debug test measured median warm calls of 51, 108, 300, 100 and 315 ms in table order, including file reading. The median difference between adapter wall time and the sum of reported native stages was 63 ms. All five outputs matched both unpatched native variants exactly. Four matched official E2E exactly. On dots, the full-context reference used a dash where the windowed candidate changed punctuation. All words matched. This measures agreement, not human-reference accuracy.

## Archive diagnostic, 2026-12-13

Apple M1 Max, 27 distinct production dictations totaling 550.776 seconds. Within each duration band (2–10 s, 10–25 s, 25 s and above), take the nine latest usable mono 16 kHz recordings with Cyrillic in the archived Whisper Q8 raw transcript. Use each saved WAV directly. The original human-reviewed snapshot was unavailable. The scores below measure disagreement with independent machine transcripts and cannot establish human accuracy or authorize release.

One excluded warmup and three timed Metal calls per native model and recording, four threads, rotating order. All 243 calls passed. Speed uses total duration divided by summed per-recording warm medians. Load is median process model load. RSS is process peak and excludes some GPU allocations. Official E2E ran separately on the same WAVs as a full-context text reference.

| Model | Speed | Median warm ms | Load ms | Peak RSS MiB | Base WER/CER % | Aliases WER/CER % |
|---|---:|---:|---:|---:|---:|---:|
| 600M F16 | 130.20× | 86.85 | 3525 | 1247 | 14.16 / 9.10 | 12.04 / 6.41 |
| v4 F16 | 296.21× | 41.50 | 110 | 157 | 11.87 / 7.87 | 10.67 / 6.18 |
| v4 Q8_0 | 285.31× | 42.17 | 97 | 159 | 12.02 / 8.00 | 10.82 / 6.31 |
| Official v4 | — | — | — | — | 12.48 / 7.90 | 11.28 / 6.21 |

Both hesitation-filtered protocols produced the same scores as their unfiltered counterparts. Q8_0 was faster than 600M on every recording. Q8_0 matched F16 exactly on 23/27 and official v4 on 20/27 (24 and 21 after base normalization). All 18 recordings under 25 seconds matched across all v4 variants. All v4 outputs started uppercase and ended with punctuation, compared with zero for 600M. Text review found stronger Russian phrasing and some English technical terms, but also transliteration, missing terms and a material version/ordinal merge in Q8_0. The association with longer recordings does not isolate a cause. No transcript excerpts or audio are included here.

For a separate diagnostic snapshot with 27 entries containing id, audio, sha256, duration and reference, pin its digest before evaluation. Keep the snapshot, WAVs and all outputs under a private ignored directory. Use the same environments as above.

```sh
uv run --no-project --python 3.13 --with soundfile==0.14.0 --with jiwer==4.0.0 python "$R/perftest.py" --archive "$DATASET" --archive-sha256 "$DIGEST" --output "$OUT/native"
"$S/scripts/envs/gigaam-v4/.venv/bin/python" "$R/reference.py" --dataset "$DATASET" --sha256 "$DIGEST" > "$OUT/official.jsonl"
uv run --no-project --python 3.13 --with soundfile==0.14.0 --with jiwer==4.0.0 python "$R/compare_reference.py" "$DATASET" "$DIGEST" "$OUT/native" "$OUT/official.jsonl" > "$OUT/comparison.json"
```
