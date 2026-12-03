#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

DEST="$HOME/Library/Application Support/OpenThock/Packs"
mkdir -p "$DEST"

shopt -s nullglob
for directory in recorded-packs/*/; do
    name="$(basename "$directory")"
    ditto "$directory" "$DEST/$name"
    echo "Installed $name"
done

echo "Restart OpenThock or import the folders from Settings to see the packs."
