#!/usr/bin/env bash
# Packs the plugin; a double click on the file installs it. The same files make the same bytes.
set -euo pipefail

dir="$(cd "$(dirname "$0")" && pwd)"
out="$dir/pixelart-studio.aseprite-extension"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

files=(package.json main.lua client.lua png.lua get.sh LICENSE)
cp "${files[@]/#/$dir/}" "$work"
touch -d 2026-01-01T00:00:00Z "$work"/*
chmod 644 "$work"/*
rm -f "$out"
(cd "$work" && TZ=UTC zip -q -X "$work/out.zip" "${files[@]}")
mv "$work/out.zip" "$out"
echo "Built $(basename "$out") ($(wc -c < "$out" | tr -d ' ') bytes)"
