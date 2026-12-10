#!/usr/bin/env bash
# usage: godot.sh <max-seconds> <godot arguments...>
# Runs Godot with a hard time limit and closes any leftover instance that was started for this project.
#   GODOT=<path to the console exe> overrides where Godot is looked for.
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -W)"
PROJ="$(cd "$HERE/../.." && pwd -W)"
GODOT="${GODOT:-$LOCALAPPDATA/Programs/Godot/4.7.2-stable-win64/Godot_v4.7.2-stable_win64_console.exe}"
LIMIT="$1"; shift
timeout --kill-after=5 "$LIMIT" "$GODOT" "$@" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'
RC="${PIPESTATUS[0]}"
if [ "$RC" = 124 ] || [ "$RC" = 137 ]; then echo "!!! godot.sh: time limit of ${LIMIT}s exceeded (rc=$RC), closing leftovers"
  powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name like 'Godot%'\" | Where-Object { \$_.CommandLine -match '$(basename "$PROJ")' } | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force }" >/dev/null 2>&1
fi
echo "--- exit: $RC ---"
