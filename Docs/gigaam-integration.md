# GigaAM v4 in VoicePen

VoicePen ships one GigaAM profile for automatic Russian and English dictation and Meetings. It uses greedy E2E RNN-T decoding, preserving casing, numbers and punctuation. The 255 MB Q8_0 GGUF is downloaded only after confirmation and verified by size and SHA-256. Whisper remains recommended. Existing 600M selections migrate to v4, including compatible remembered languages. Unsupported legacy languages fall back to automatic recognition for the migrated selection. User history keeps its original model identity.

The old files never satisfy a v4 request. Installation or the next launch verifies the new model before retiring managed old weights, partial downloads and completion markers. Active use delays cleanup. Other files and symbolic links are left alone.

## Runtime

The [native recipe](../Vendor/transcribe-native/README.md) builds a private transcribe.cpp framework. The pinned encoder uses Metal with host feature extraction and host RNN-T decoding. Long audio is stitched in encoder space with windows up to 25 seconds, approximately two seconds of overlap context per side and Zapformer stride alignment. One continuous decoder consumes the retained frames.

The adapter aligns SentencePiece output to UTF-8 bytes before applying dictionary replacements. Native positions can repeat within one encoder frame. Missing alignment leaves plain text intact. Confidence uses normalized emitted-token evidence independently of timestamp display. The v4 review threshold of 0.4 is provisional pending labeled calibration. Timing and posteriors never require a second recognition pass.

## Verification

Run the following from the repository root using a private scratch directory. The regular unit suite uses temporary installations. Hosted integration needs a model entry, both models and a mono 16 kHz WAV to exercise actual inference.

```sh
make test
make build
P="$PWD/.local/asr-quality/v4-probe"
jq '.compatibleModels[] | select(.backend == "gigaAM")' VoicePen/Resources/model-manifest.json > "$P/entry.json"
bash scripts/prepare-gigaam-hosted-fixtures.sh "$P/entry.json" "$P/v4-Q8_0.gguf" "$WHISPER_BIN" "$WAV" "$P/hosted"
TEST_RUNNER_VOICEPEN_GIGAAM_HOSTED_CONFIG="$P/hosted/config.json" make integration-test
bash scripts/run-gigaam-coexistence.sh "$P/v4-Q8_0.gguf" "$WHISPER_BIN" "$PCM" "$P/coexistence"
```

PCM is raw mono Float32 at 16 kHz. Both native load orders, cancellation, reuse and symbol isolation are checked independently of the app. For the long-input check, prepare a two-hour sparse WAV using Tools/GigaAMIntegration/prepare_stress.py with speech of at least eight words. Run the following in a fresh directory.

```sh
uv run --no-project --python 3.13 --with soundfile==0.14.0 --with numpy python Tools/GigaAMIntegration/prepare_stress.py --speech "$WAV" --output "$P/stress.wav"
VOICEPEN_GIGAAM_MODEL="$P/v4-Q8_0.gguf" VOICEPEN_GIGAAM_MODEL_ENTRY="$P/entry.json" \
VOICEPEN_GIGAAM_STRESS_INPUT="$P/stress.wav" VOICEPEN_GIGAAM_STRESS_SPEECH="$WAV" \
VOICEPEN_GIGAAM_STRESS_OUTPUT="$P/stress-result.json" make test TEST_FILTER=productionAdapterProcessesBoundedTwoHourMaster
python3 Tools/GigaAMIntegration/check_stress.py --result "$P/stress-result.json" --output "$P/stress-evidence.json"
```

On an M1 Max with macOS 27.2.1 the Swift adapter consumed 115,200,000 samples in 65.3 s with peak process RSS 1.68 GiB. Speech was present at both ends, with the last word ending at 7200 s. This checks duration and anchor retention. It does not measure continuous speech accuracy or guarantee every interior frame.

## Acceptance

The five public fixtures verify native and Swift output and performance. The private 27-recording evaluation remains required for rollout. Run the same Swift adapter test with VOICEPEN_GIGAAM_EVALUATION_DATASET, VOICEPEN_GIGAAM_MODEL, VOICEPEN_GIGAAM_MODEL_ENTRY and VOICEPEN_GIGAAM_OUTPUT using `make test TEST_FILTER=productionAdapterRunsFrozenPreprocessedInputs`. Use Tools/GigaAMIntegration/score_adapter.py with the matching native report. Keep outputs private. The archived normalization policies are immutable.

See the [asset record](model-assets/GIGAAM-V4.md) and [ADR-0015](adr/2026-12-13-gigaam-v4.md). The distribution candidate is unaccepted pending frozen quality evidence and actual macOS 15 verification. The model-only GitHub release passed public readback. The [27-recording archive diagnostic](../openspec/changes/archive/2026-12-13-replace-gigaam-600m-with-v4/research/README.md) uses Whisper transcripts and cannot establish human-reference accuracy. Review confidence calibration separately before distribution.
