# Idle Lab

A slow, offline incremental for Android. Drag medieval crafts onto a board as cards, wire them together, and let them run. Five skills, 62 cards, 30 relics, and about a year to max it all. Made with Godot 4.7.

Install through [Obtainium](https://github.com/ImranR98/Obtainium) with this repo's address, or download `IdleLab.apk` from Releases.

- `scripts/data.gd`: every card, good, skill and relic. `scripts/lab.gd`: the rules and saves. `scripts/board.gd`: layout, wires and touch. `scripts/main.gd`: drawing, the first steps and time away. `scripts/save.gd`: save file.
- `tools/cards.py`: the list of cards and goods, with prices worked out; run it after changing one, it writes them into `scripts/data.gd`.
- `tools/test.sh <folder>`: touch test with pictures. `tests/logic.gd`: rules. `tests/oldsave.gd`: saves from 1.0.0 and 1.5.0 still load. `tools/year.sh`: simulates a year of play.
- `tools/trial.sh <version>`: builds a trial app that installs beside the real one.
- `tools/release.ps1 <version> "<notes>"`: builds and publishes a release.
