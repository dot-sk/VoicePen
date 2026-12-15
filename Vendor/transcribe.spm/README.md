# VoicePen GigaAM package

Xcode and SwiftPM share the checked-in arm64 v4 XCFramework. The candidate manifest pins source, dependencies, licenses, resources, binary and model identities. It remains a local evaluation candidate pending the full quality and distribution checks.

To refresh this wrapper from an identical verified local package, run

```sh
bash scripts/prepare-gigaam-runtime.sh .local/asr-quality/gigaam-v4-rebuild/package --allow-unaccepted-candidate
```

The script verifies the exact candidate manifest before replacing artifacts. See [native rebuild](../transcribe-native/README.md) and [integration evidence](../../Docs/gigaam-integration.md).

The same isolated binary also serves Nemotron English Q8_0 through the offline API. `asr-profiles.json` binds both application profiles to the native package and binary hashes. GigaAM supports streaming dictation with the pinned Q8_0 weights and retains its offline bilingual windows and timing policy. Nemotron stays English-only with final text. See [the English model asset guide](../../Docs/model-assets/NEMOTRON-ENGLISH.md).
