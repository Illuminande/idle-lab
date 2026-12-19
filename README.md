# Idle Lab

A slow, offline incremental for Android, about a medieval village: part wiring game, part factory planner. Eight skills, 26 buildings and 42 goods. Every building wants three goods from the others, and neighbours standing side by side share by themselves. Cottages buy four different goods each. Lines carry the rest, and everything runs on steady rates. Growing a building doubles it, and levels bring their bonuses by themselves. Made with Godot 4.7.

Install through [Obtainium](https://github.com/ImranR98/Obtainium) with this repo's address, or download `IdleLab.apk` from Releases.

- `scripts/data.gd`: every building, good, recipe, perk, relic and coffer. `scripts/lab.gd`: the rules, the rate solver and the planner. `scripts/main.gd`: board, touch and the tutorial. `scripts/panels.gd`: panels. `scripts/look.gd`: colours, lettering and shapes. `scripts/save.gd`: save file.
- `tools/test.sh <folder>`: UI test with screenshots. `tests/logic.gd`: rules and saves. `tests/oldsave.gd`: saves from 1.0.0 and 1.3.0 still load. `tools/year.sh`: simulates a year of play. `tests/village.gd`: pictures of the sample village.
- `tools/trial.sh <version>`: builds a trial app that installs beside the real one.
- `tools/release.ps1 <version> "<notes>"`: builds and publishes a release.
