#!/bin/bash
# Plays a simulated year: tools/year.sh [visits per day] [max days] [seed] [matched|loose]
G="$LOCALAPPDATA/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.2-stable_win64_console.exe"
cd "$(dirname "$0")/.." && timeout 590 "$G" --headless --path . -s res://tests/year.gd -- "${1:-3}" "${2:-700}" "${3:-1}" "${4:-matched}" 2>&1 | grep --line-buffered -E "Lv|opens|\*\*|SCRIPT|rror:"
