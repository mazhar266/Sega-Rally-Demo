#!/usr/bin/env bash
# Compile check of every script and shader of the Godot project; prints a summary of errors.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -W)"
LOG="$TEMP/rally-check.log"
bash "$HERE/godot.sh" 120 --headless --path "$HERE/../.." res://debug/check.tscn > "$LOG" 2>&1
grep -n "SCRIPT ERROR\|SHADER ERROR\|\[check\]" "$LOG" | sort -u -t: -k2 | sort -n
echo "--- shader compile failures: $(grep -c 'Shader compilation failed' "$LOG") | script load failures: $(grep -c 'Failed to load script' "$LOG")"
