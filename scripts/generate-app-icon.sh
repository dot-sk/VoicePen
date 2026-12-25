#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_ICON_DIR="$ROOT_DIR/VoicePen/Assets.xcassets/AppIcon.appiconset"
MASTER_ICON="$(mktemp -d)/Listik.png"
trap 'rm -f "$MASTER_ICON" && rmdir "$(dirname "$MASTER_ICON")"' EXIT

command -v magick >/dev/null 2>&1 || {
  printf "ImageMagick is required. Install it with: brew install imagemagick\n" >&2
  exit 127
}

magick "$ROOT_DIR/VoicePenIcon.png" -resize 840x840 -gravity center -background none -extent 1024x1024 \
  \( -size 1024x1024 xc:none -fill white -draw "roundrectangle 92,92 931,931 190,190" -alpha extract \) \
  -alpha off -compose CopyOpacity -composite "$MASTER_ICON"

magick "$MASTER_ICON" -resize 16x16 "$APP_ICON_DIR/icon_16x16.png"
magick "$MASTER_ICON" -resize 32x32 "$APP_ICON_DIR/icon_16x16@2x.png"
magick "$MASTER_ICON" -resize 32x32 "$APP_ICON_DIR/icon_32x32.png"
magick "$MASTER_ICON" -resize 64x64 "$APP_ICON_DIR/icon_32x32@2x.png"
magick "$MASTER_ICON" -resize 128x128 "$APP_ICON_DIR/icon_128x128.png"
magick "$MASTER_ICON" -resize 256x256 "$APP_ICON_DIR/icon_128x128@2x.png"
magick "$MASTER_ICON" -resize 256x256 "$APP_ICON_DIR/icon_256x256.png"
magick "$MASTER_ICON" -resize 512x512 "$APP_ICON_DIR/icon_256x256@2x.png"
magick "$MASTER_ICON" -resize 512x512 "$APP_ICON_DIR/icon_512x512.png"
magick "$MASTER_ICON" -resize 1024x1024 "$APP_ICON_DIR/icon_512x512@2x.png"

printf "Generated AppIcon PNGs in %s\n" "$APP_ICON_DIR"
