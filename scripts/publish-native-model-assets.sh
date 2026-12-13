#!/usr/bin/env bash
set -euo pipefail
profile="${1:?native profile is required}"
shift
case "$profile" in
  gigaam)
    plan_name=gigaam-publication-plan.json
    preparation_tool=Tools/GigaAMIntegration/prepare_publication.py
    acceptance="${GIGAAM_MODEL_ACCEPTANCE_REPORT:-}"
    title="GigaAM v4 E2E RNN-T Q8_0"
    ;;
  nemotron)
    plan_name=nemotron-publication-plan.json
    preparation_tool=Tools/NemotronIntegration/publication.py
    acceptance="${NEMOTRON_MODEL_ACCEPTANCE_REPORT:-}"
    title="Nemotron English Q8_0"
    ;;
  *) printf 'Unsupported native model profile\n' >&2; exit 64;;
esac
assets="${1:?Usage: publish-model-assets.sh --gigaam ASSETS_DIR [--dry-run|--publish|--verify-only]}"
mode="${2:---dry-run}"
case "$mode" in --dry-run|--publish|--verify-only) ;; *) printf 'Unknown mode\n' >&2; exit 64;; esac
assets="$(cd "$assets" && pwd)"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
plan="$assets/$plan_name"
python3 "$repo_root/$preparation_tool" "$assets" --verify
repository="$(jq -r .repository "$plan")"
tag="$(jq -r .tag "$plan")"
commit="$(jq -r .targetCommit "$plan")"
names=("$(jq -r '.assets[0].name' "$plan")" "$(jq -r '.assets[1].name' "$plan")")
if [[ "$mode" == --dry-run ]]; then
  jq '. + {remoteChecked:false, action:"Create a new immutable non-latest release; refuse any existing release; verify both public downloads before emitting the model entry"}' "$plan"
  exit 0
fi
work="$(mktemp -d /private/tmp/voicepen-gigaam-publish.XXXXXX)"
trap 'rm -rf "$work"' EXIT
rm -f "$assets/verified-model-manifest-entry.json" "$assets/publication-receipt.json"
exists=false
if gh api "repos/$repository/releases/tags/$tag" > "$work/release.json" 2> "$work/api-error"; then
  exists=true
elif ! rg -q 'HTTP 404' "$work/api-error"; then
  printf 'Cannot determine remote release state; refusing mutation.\n' >&2
  exit 69
else
  gh api --paginate --slurp "repos/$repository/releases?per_page=100" > "$work/release-pages.json"
  jq --arg tag "$tag" '[.[][] | select(.tag_name == $tag)]' "$work/release-pages.json" > "$work/matching-releases.json"
  count="$(jq length "$work/matching-releases.json")"
  if [[ "$count" == 1 ]]; then
    jq '.[0]' "$work/matching-releases.json" > "$work/release.json"
    exists=true
  elif [[ "$count" != 0 ]]; then
    printf 'Ambiguous remote release state; refusing mutation.\n' >&2
    exit 69
  fi
fi
if [[ "$mode" == --publish ]]; then
  if [[ "$exists" == true ]]; then
    printf 'Release %s already exists; no assets or release state will be replaced. Use --verify-only for a published release.\n' "$tag" >&2
    exit 73
  fi
  if [[ -z "$acceptance" ]]; then
    printf 'A reviewed acceptance report is required for publication.\n' >&2
    exit 64
  fi
  python3 "$repo_root/$preparation_tool" "$assets" --verify --acceptance "$acceptance"
  if ! gh api "repos/$repository/immutable-releases" --jq .enabled | rg -qx true; then
    printf 'Cannot establish that immutable releases are enabled.\n' >&2
    exit 69
  fi
  if gh api "repos/$repository/git/ref/tags/$tag" > /dev/null 2> "$work/api-error"; then
    printf 'Tag %s already exists; refusing to reuse it.\n' "$tag" >&2
    exit 73
  elif ! rg -q 'HTTP 404' "$work/api-error"; then
    printf 'Cannot determine remote tag state; refusing mutation.\n' >&2
    exit 69
  fi
  gh api "repos/$repository/commits/$commit" --jq .sha | rg -qx "$commit"
  cat > "$work/notes.md" <<EOF
$title model assets for local VoicePen recognition.

The notices archive contains redistribution terms, required attribution,
checkpoint and conversion provenance, runtime notices, and the model SHA-256.
This release contains model assets. Application updates use the existing appcast.

$(jq -r '.assets[] | "\(.sha256)  \(.name)"' "$plan")
EOF
  gh release create "$tag" --repo "$repository" --target "$commit" --draft --latest=false --title "$title model assets ($tag)" --notes-file "$work/notes.md"
  gh api --paginate --slurp "repos/$repository/releases?per_page=100" > "$work/release-pages.json"
  release_id="$(jq -er --arg tag "$tag" --arg commit "$commit" '[.[][] | select(.tag_name == $tag and .target_commitish == $commit and .draft == true)] | if length == 1 then .[0].id else error("Cannot identify the created draft") end' "$work/release-pages.json")"
  gh release upload "$tag" "$assets/${names[0]}" "$assets/${names[1]}" --repo "$repository"
  gh api "repos/$repository/releases/$release_id" > "$work/release.json"
  jq -e '.draft == true and (.assets | length == 2)' "$work/release.json" >/dev/null
  for name in "${names[@]}"; do
    size="$(jq -r --arg name "$name" '.assets[] | select(.name == $name) | .byteSize' "$plan")"
    sha="$(jq -r --arg name "$name" '.assets[] | select(.name == $name) | .sha256' "$plan")"
    jq -e --arg name "$name" --argjson size "$size" --arg digest "sha256:$sha" \
      '[.assets[] | select(.name == $name and .size == $size and .digest == $digest and .state == "uploaded")] | length == 1' \
      "$work/release.json" >/dev/null
  done
  gh api --method PATCH "repos/$repository/releases/$release_id" -F draft=false -f make_latest=false > "$work/release.json"
elif [[ "$exists" != true ]]; then
  printf 'No published release exists to verify.\n' >&2
  exit 69
fi
jq -e --arg tag "$tag" --arg commit "$commit" '.draft == false and .immutable == true and .tag_name == $tag and .target_commitish == $commit and (.assets | length == 2)' "$work/release.json" >/dev/null
for name in "${names[@]}"; do
  url="https://github.com/$repository/releases/download/$tag/$name"
  size="$(jq -r --arg name "$name" '.assets[] | select(.name == $name) | .byteSize' "$plan")"
  sha="$(jq -r --arg name "$name" '.assets[] | select(.name == $name) | .sha256' "$plan")"
  jq -e --arg name "$name" --argjson size "$size" '.assets[] | select(.name == $name) | .size == $size' "$work/release.json" >/dev/null
  curl --fail --location --retry 3 --retry-all-errors --connect-timeout 20 --max-time 1800 --proto '=https' --proto-redir '=https' --output "$work/$name" "$url"
  [[ "$(stat -f %z "$work/$name")" == "$size" ]]
  [[ "$(shasum -a 256 "$work/$name" | awk '{print $1}')" == "$sha" ]]
done
url="https://github.com/$repository/releases/download/$tag/${names[0]}"
jq --arg url "$url" '.downloadURL=$url' "$assets/model-manifest-entry.json" > "$work/verified-model-manifest-entry.json"
mv "$work/verified-model-manifest-entry.json" "$assets/verified-model-manifest-entry.json"
jq -n --arg repository "$repository" --arg tag "$tag" --arg url "$url" --argjson assets "$(jq .assets "$plan")" '{verified:true,repository:$repository,tag:$tag,modelURL:$url,assets:$assets}' > "$assets/publication-receipt.json"
printf 'Both public assets verified. Model entry: %s/verified-model-manifest-entry.json\n' "$assets"
