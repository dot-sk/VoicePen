# English release check

See [model delivery](../../Docs/model-assets/NEMOTRON-ENGLISH.md) and [the paired comparison](../../Docs/evaluate-nemotron-ggml.md). Only use public or synthetic inputs for this check. Do not commit the working directory.

Use Python 3.12 for deterministic sampling, DuckDB for the pinned parquet, ffmpeg, NumPy and the [no-speech tools](../NoSpeech/README.md). Prepare their public mini.zip and ESC inputs and run their build and ESC steps first. Start from the repository root with a fresh output directory.

```sh
umask 077
d=.local/english-acceptance
curl -fLsS https://huggingface.co/datasets/hf-internal-testing/librispeech_asr_dummy/resolve/5be91486e11a2d616f4ec5db8d3fd248585ac07a/clean/validation-00000-of-00001.parquet -o .local/libri.parquet
uv run --no-project --python 3.12 --with duckdb python Tools/NemotronIntegration/prepare_acceptance.py "$d" .local/libri.parquet .local/no-speech/mini.zip
python3.12 Tools/NemotronIntegration/prepare_negatives.py .local/no-speech/esc "$d/noise"
python3.12 Tools/NemotronIntegration/prepare_conditioned.py "$d"
cp -c .local/lid/ggml/en.gguf "$d/en.gguf"
mkdir -p "$d/short/fixtures"
for word in two three; do
  say -v Samantha -o "$d/$word.aiff" "$word"
  ffmpeg -loglevel error -i "$d/$word.aiff" -ar 16000 -ac 1 -c:a pcm_f32le "$d/short/fixtures/$word.wav"
done
make integration-test INTEGRATION_TEST_ACTION='build-for-testing -configuration Release ENABLE_TESTABILITY=YES'
```

Check the short input hashes against the report. Voice packages can change. Use the original local fixtures for byte-identical comparisons. Use a regular file or hard link for en.gguf. A symlink does not meet the managed file checks.

Use Tools/GigaAMIntegration/prepare_hosted_run.py on the generated xctestrun and Release/VoicePen.app to run from a fresh bundle-only copy. Set VOICEPEN_ENGLISH_ACCEPTANCE to the absolute path of the prepared directory in the copied xctestrun target's EnvironmentVariables. The existing GigaAM and Whisper native configuration variables can be used alongside it. Run `make integration-test INTEGRATION_TEST_ACTION=test-without-building INTEGRATION_TEST_RUN=/absolute/path/to/relocated.xctestrun`. Inspect the aggregate metrics and test assertions. The hosted upgrade test needs a promoted manifest. The test target does not authorize or publish releases.
