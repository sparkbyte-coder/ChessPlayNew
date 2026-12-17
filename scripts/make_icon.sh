#!/bin/zsh
# Builds Resources/AppIcon.icns: a Cburnett bishop on a 2×2 board corner (variant: dark (default) or light).
set -euo pipefail
cd "$(dirname "$0")/.."
VARIANT="${1:-dark}"
TMP="$(mktemp -d)"
PIECE=$([[ "$VARIANT" == light ]] && echo wB || echo bB)
swift scripts/make_icon.swift "Resources/Pieces/cburnett/$PIECE.svg" "$TMP/icon.png"
SET="$TMP/AppIcon.iconset"; mkdir "$SET"
for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/icon.png" --out "$SET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
cp "$TMP/icon.png" docs/icon.png
rm -rf "$TMP"
echo "Wrote Resources/AppIcon.icns and docs/icon.png ($VARIANT bishop)"
