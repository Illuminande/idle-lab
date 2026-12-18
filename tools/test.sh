#!/bin/bash
# Off-screen UI test: tools/test.sh <screenshot folder>
G="$LOCALAPPDATA/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.2-stable_win64_console.exe"
cd "$(dirname "$0")/.." && timeout 150 "$G" --path . --position -20000,-20000 --resolution 432x936 --audio-driver Dummy -s res://tests/wiretest.gd -- "$1" 2>&1 | grep -E "PASS|FAIL|INFO|DONE|ERROR|at:"
