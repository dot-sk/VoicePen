#!/usr/bin/env bash
set -euo pipefail
exec bash "$(dirname "${BASH_SOURCE[0]}")/publish-native-model-assets.sh" gigaam "$@"
