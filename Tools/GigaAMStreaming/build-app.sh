#!/bin/sh
# Copy the standard build into a private workspace for the Swift smoke checks.
set -eu
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
umask 077
mkdir -p .local
D=$(mktemp -d "$PWD/.local/gigaam-app.XXXXXX")
echo "Workspace: $D"
make build CONFIGURATION=Debug
app="$D/VoicePen.app"
ditto "$(make -s app-path CONFIGURATION=Debug)" "$app"
codesign --verify --strict --deep "$app"
printf 'Standard Debug app: %s\n' "$app"
