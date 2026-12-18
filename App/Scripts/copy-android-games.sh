#!/usr/bin/env bash
# Copies the games the profile list offers, Mudlet's connection dialog's, from a checkout of Mudlet/android, where
# its scripts/sync-mudlet-games.py makes them from Mudlet's src/TGameDetails.h at a pinned Mudlet commit:
#   App/Scripts/copy-android-games.sh ../android
# Replaces App/Resources/Games (games.json and icons/) and prints the Android commit to note in docs/listed-games.md.
set -euo pipefail

android=${1:?the path of a Mudlet/android checkout}
from=$android/app/src/main/assets/games
to=$(dirname "$0")/../Resources/Games

[ -f "$from/games.json" ] || { echo "no games.json in $from" >&2; exit 1; }
rm -rf "$to"
mkdir -p "$to"
cp "$from/games.json" "$to/"
cp -R "$from/icons" "$to/"
echo "Copied from Mudlet/android $(git -C "$android" rev-parse HEAD), Mudlet $(python3 -c \
  'import json,sys; print(json.load(open(sys.argv[1]))["mudletCommit"])' "$to/games.json")"
