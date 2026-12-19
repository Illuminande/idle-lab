# Idle Lab

A slow, offline incremental for Android, about a medieval works: part wiring game, part factory planner. Eight skills, 25 buildings and 42 goods, joined by lines and run on steady rates. Made with Godot 4.7.

Install through [Obtainium](https://github.com/ImranR98/Obtainium) with this repo's address, or download `IdleLab.apk` from Releases.

- `scripts/data.gd`: every building, good, recipe, lore, relic and coffer. `scripts/lab.gd`: the rules, the rate solver and the planner. `scripts/main.gd`: board and touch. `scripts/panels.gd`: panels. `scripts/look.gd`: colours, lettering and shapes. `scripts/save.gd`: save file.
- `tools/test.sh <folder>`: UI test with screenshots. `tests/logic.gd`: rules and saves. `tests/oldsave.gd`: a 1.0.0 save still loads. `tools/year.sh`: simulates a year of play.
- `tools/trial.sh <version>`: builds a trial app that installs beside the real one.
- `tools/release.ps1 <version> "<notes>"`: builds and publishes a release.
