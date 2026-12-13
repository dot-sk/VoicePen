# VoicePen GigaAM package

Xcode and SwiftPM share the checked-in arm64 v4 XCFramework. The candidate manifest pins source, dependencies, licenses, resources, binary and model identities. It remains a local evaluation candidate pending the full quality and distribution checks.

To refresh this wrapper from an identical verified local package, run

```sh
bash scripts/prepare-gigaam-runtime.sh .local/asr-quality/v4-probe/package --allow-unaccepted-candidate
```

The script verifies the exact candidate manifest before replacing artifacts. See [native rebuild](../transcribe-native/README.md) and [integration evidence](../../Docs/gigaam-integration.md).
