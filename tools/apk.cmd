@echo off
rem Builds build\IdleLab.apk and, if a phone is plugged in with USB debugging, installs and opens it.
set "GODOT=%LOCALAPPDATA%\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe"
set "ADB=%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe"
if not exist "%~dp0..\build" mkdir "%~dp0..\build"
"%GODOT%" --headless --path "%~dp0.." --export-debug "Android" build/IdleLab.apk
"%ADB%" install -r "%~dp0..\build\IdleLab.apk" && "%ADB%" shell monkey -p com.illuminande.idlelab -c android.intent.category.LAUNCHER 1
