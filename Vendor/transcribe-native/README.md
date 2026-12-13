# VoicePen GigaAM v4 native runtime

The app and SwiftPM use the checked-in arm64 XCFramework under Vendor/transcribe.spm. A normal build needs no Python, converter, external Metal library or local weights. This recipe rebuilds an evaluation candidate. See [patch scope](PATCHES.md) and [input pins](pins.json).

## Build from the repository root

Use Xcode and uv. Start with a new ignored work directory. The source archive is verified before extraction. Model bytes must match the independent official conversion recorded in pins.json.

```sh
set -eu
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
V=Vendor/transcribe-native
P=.local/asr-quality/gigaam-v4-rebuild
mkdir -p .local/asr-quality
mkdir "$P"
commit=$(jq -r .upstream.commit "$V/pins.json")
curl -fsSL "https://codeload.github.com/handy-computer/transcribe.cpp/tar.gz/$commit" -o "$P/source.tar.gz"
url=$(jq -r '.compatibleModels[] | select(.backend == "gigaAM") | .downloadURL' VoicePen/Resources/model-manifest.json)
curl -fsSL "$url" -o "$P/v4-Q8_0.gguf"
uv run --no-project --python 3.13 python "$V/tools/prepare.py" --archive "$P/source.tar.gz" --output "$P/src"
uv run --no-project --python 3.13 --with cmake==4.5.1 python "$V/tools/build.py" --cmake cmake --source "$P/src" --build "$P/build" --mode framework
uv run --no-project --python 3.13 python "$V/tools/package.py" build --source "$P/src" --build "$P/build" --output "$P/package" --model "$P/v4-Q8_0.gguf"
uv run --no-project --python 3.13 python "$V/tools/package.py" verify "$P/package"
```

For conversion from ai-sage weights use the v4 change's research/prepare.sh. Check inputs.sha256 and compare the resulting v4-Q8_0.gguf to the mirror with cmp. The package checker rejects a mismatched model, unexpected exported symbols, private dylib paths, missing licenses or altered files. Compiler, UUID and signature differences can change the binary digest. Compare clean builds with tools/package_regression.py before explicitly advancing candidate-manifest.json.

## Verification

```sh
uv run --no-project --python 3.13 --with soundfile==0.14.0 --with jiwer==4.0.0 python -m unittest discover -s Vendor/transcribe-native/tests
```

See [integration tests](../../Docs/gigaam-integration.md). tests/v4.c takes the GGUF and mono 16 kHz Float32 speech PCM. The confidence client records tokens, probabilities and timing privately. The corpus scorer reuses the archived immutable normalization rules. Retained model and runtime artifacts are independent of the installed user model.
