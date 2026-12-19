#!/bin/bash
# Builds build/IdleLabTrial.apk: same game, its own app id, so it installs beside the real one. Publishes nothing.
G="$LOCALAPPDATA/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.2-stable_win64_console.exe"
cd "$(dirname "$0")/.." && mkdir -p build
cp export_presets.cfg build/presets.keep && cp project.godot build/project.keep
trap 'cp build/presets.keep export_presets.cfg; cp build/project.keep project.godot' EXIT
sed -i 's/^custom_features=""/custom_features="trial"/; s/unique_name="com.illuminande.idlelab"/unique_name="com.illuminande.idlelab.trial"/; s/package\/name="Idle Lab"/package\/name="Idle Lab Trial"/; s/version\/name="[^"]*"/version\/name="'"$1"'"/' export_presets.cfg
sed -i 's/config\/version="[^"]*"/config\/version="'"$1"'"/' project.godot
rm -f build/IdleLabTrial.apk
"$G" --headless --path . --export-debug "Android" build/IdleLabTrial.apk 2>&1 | grep -iE "error|fail"
ls -l build/IdleLabTrial.apk
