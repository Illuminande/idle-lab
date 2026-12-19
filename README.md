# Idle Lab

A slow, offline incremental for Android, built around wiring machines together. Made with Godot 4.7.

Install through [Obtainium](https://github.com/ImranR98/Obtainium) with this repo's address, or download `IdleLab.apk` from Releases.

- `scripts/lab.gd`: all game rules and numbers. `scripts/main.gd`: board and touch. `scripts/panels.gd`: panels. `scripts/look.gd`: colours, lettering and shapes. `scripts/save.gd`: save file.
- `tools/test.sh <folder>`: UI test with screenshots. `tests/logic.gd`: rules and saves. `tests/oldsave.gd`: a 1.0.0 save still loads. `tools/year.sh`: simulates a year of play.
- `tools/release.ps1 <version> "<notes>"`: builds and publishes a release.
