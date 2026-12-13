#!/usr/bin/env bash
set -euo pipefail
model="${1:?MODEL_GGUF is required}"
output="${2:?OUTPUT_DIR is required}"
package="${3:?PACKAGE_DIR is required}"
[[ "$#" == 3 ]] || exit 64
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 "$repo_root/Tools/NemotronIntegration/publication.py" "$output" --model "$model" --package "$package"
