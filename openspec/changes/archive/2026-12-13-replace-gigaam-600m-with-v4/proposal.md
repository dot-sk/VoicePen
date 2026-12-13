# Replace GigaAM Multilingual 600M with GigaAM v4

## Why

VoicePen needs formatted Russian and English dictation with mixed-language terms. Evaluate the smaller v4 E2E RNN-T model against the installed 600M profile before replacing it in dictation and Meetings.

## What Changes

- **BREAKING** Replace the five-language GigaAM choice with one offline Russian/English model. Kazakh, Kyrgyz and Uzbek support through this backend ends.
- Migrate saved 600M selections to v4. Require a confirmed download of new weights and retire managed 600M weights after verified replacement. Preserve session history.
- Use pinned transcribe.cpp with Metal and the official ai-sage checkpoint. Compare F16 and Q8_0 privately, ship one validated precision.
- Remove the 600M runtime, patches, distribution recipes and CTC-only paths. Preserve dictionary, timing, speaker labels, review evidence and existing model lifecycle guarantees.

## Capabilities

### New Capabilities

- `native-gigaam-v4-runtime` owns v4 inference, conversion and acceptance.

### Modified Capabilities

- `native-gigaam-600m-runtime` retires the superseded profile.
- `local-transcription-model-handling` updates selection, migration, controls and diagnostics.
- `dictation-word-confidence` replaces CTC evidence with RNN-T evidence.

## Impact

Affects the isolated native package, asset manifest, saved model references, Swift adapter, diagnostics and tests. The research benchmark is independent of app rollout. Model assets were published under separate authorization. No app release, streaming, new ASR service or change to the recommended Whisper model.
