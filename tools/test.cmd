@echo off
rem Runs the wiring test off-screen and saves screenshots to the folder given (default: build\shots).
set "GODOT=%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe"
set "OUT=%~1"
if "%OUT%"=="" set "OUT=%~dp0..\build\shots"
if not exist "%OUT%" mkdir "%OUT%"
"%GODOT%" --path "%~dp0.." --position -20000,-20000 --resolution 720x1560 -s res://tests/wiretest.gd -- "%OUT%"
