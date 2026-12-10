#!/usr/bin/env bash
# Runs the Godot build with the test harness and keeps the screenshots in a named folder.
#   shoot.sh <name> [extra user args...]        -> $TEMP/rally-godot/<name>/fNNNNN.png (+ log.txt)
#   RES=1280x720 shoot.sh ...                   another window size (default 1440x810)
# The extra arguments are the switches of debug/harness.gd and scripts/rally.gd (at=, keys=, hud=0, ...).
NAME="$1"; shift
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -W)"
PROJ="$HERE/../.."
OUT="$TEMP/rally-godot/$NAME"
rm -rf "$OUT"; mkdir -p "$OUT"
bash "$HERE/godot.sh" "${LIMIT:-200}" --path "$PROJ" --resolution "${RES:-1440x810}" --disable-vsync -- shots="$OUT" "$@" > "$OUT/log.txt" 2>&1
grep -n "SCRIPT ERROR\|^ERROR\|WARNING\|\[harness\] \(car\|wall\|game\|draw\)" "$OUT/log.txt" | sed -E 's/^[0-9]+://' | sort | uniq -c | sort -rn | head -12
ls "$OUT"/*.png 2>/dev/null | wc -l
