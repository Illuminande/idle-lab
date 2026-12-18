# Builds the APK, pushes, and publishes a GitHub release that Obtainium picks up.
# Usage: powershell -File tools\release.ps1 0.2 "What changed"
param([Parameter(Mandatory)][string]$Version, [string]$Notes = "Update")
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")
$godot = "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64_console.exe"
$gh = "C:\Program Files\GitHub CLI\gh.exe"
function Assert-Ok($what) { if ($LASTEXITCODE -ne 0) { throw "$what failed ($LASTEXITCODE)" } }

# Android only accepts an update when version/code goes up.
$preset = Join-Path (Get-Location) "export_presets.cfg"
$text = [IO.File]::ReadAllText($preset)
$code = [int][regex]::Match($text, 'version/code=(\d+)').Groups[1].Value
if ([regex]::Match($text, 'version/name="([^"]*)"').Groups[1].Value -ne $Version) { $code++ }
$text = $text -replace 'version/code=\d+', "version/code=$code" -replace 'version/name="[^"]*"', "version/name=`"$Version`""
[IO.File]::WriteAllText($preset, $text)
$proj = Join-Path (Get-Location) "project.godot"
[IO.File]::WriteAllText($proj, ([IO.File]::ReadAllText($proj) -replace 'config/version="[^"]*"', "config/version=`"$Version`""))

New-Item -ItemType Directory -Force build | Out-Null
$apk = "build\IdleLab.apk"
if (Test-Path $apk) { Remove-Item $apk }
& $godot --headless --path . --export-debug "Android" $apk
Assert-Ok "Export"
if (-not (Test-Path $apk)) { throw "No APK was built" }

git add -A; Assert-Ok "git add"
git diff --cached --quiet
if ($LASTEXITCODE -ne 0) { git commit -q -m "Release v$Version"; Assert-Ok "Commit" }
git push -q origin main; Assert-Ok "Push"
& $gh release create "v$Version" $apk --target main --title "Idle Lab v$Version" --notes $Notes
Assert-Ok "Release"
