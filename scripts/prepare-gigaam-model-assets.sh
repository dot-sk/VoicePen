#!/usr/bin/env bash
set -euo pipefail
model="${1:?Usage: prepare-gigaam-model-assets.sh MODEL_GGUF OUTPUT_DIR PACKAGE_DIR}"
output="${2:?OUTPUT_DIR is required}"
package="${3:?PACKAGE_DIR is required}"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ "$#" != 3 ]]; then
  printf 'Usage: prepare-gigaam-model-assets.sh MODEL_GGUF OUTPUT_DIR PACKAGE_DIR\n' >&2
  exit 64
fi
python3 "$repo_root/Tools/GigaAMIntegration/prepare_publication.py" "$output" --model "$model" --package "$package"
