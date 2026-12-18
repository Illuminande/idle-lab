@echo off
rem Double-click to try Idle Lab on the PC (Godot 4.7.2 from winget). Mouse drags act as touches.
set "GODOT=%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64.exe"
start "" "%GODOT%" --path "%~dp0."
