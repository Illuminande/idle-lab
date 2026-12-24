# Idle Lab

A slow, offline incremental for Android. Drag medieval crafts onto a board as cards, wire them together, and let them run. Goods go into storage through Imports, to build and upgrade with, and out again through Exports, and a Town Hall takes them to grow and open new cards. 80 cards, 24 Town Hall levels, 32 relics, and about six months to finish. Made with Godot 4.7.

Install through [Obtainium](https://github.com/ImranR98/Obtainium) with this repo's address, or download `IdleLab.apk` from Releases.

- `scripts/data.gd`: every card, good and relic. `scripts/lab.gd`: the rules and saves. `scripts/board.gd`: layout, wires and touch. `scripts/main.gd`: drawing, the first steps and time away. `scripts/save.gd`: save file.
- `tools/cards.py`: the list of cards and goods, with prices worked out; run it after changing one, it writes them into `scripts/data.gd`.
- Copies set side by side are strapped together: they share their links and are upgraded together (`row()`, `limit()` and `upgrade()` in `scripts/lab.gd`).
- `tools/test.sh <folder>`: touch test with pictures. `tests/logic.gd`: rules (add `-- 0 30` for its boards of tangled links; parts of that range can run side by side). `tests/oldsave.gd`: saves from 1.0.0, 1.5.0 and 2.3.2 still load. `tools/year.sh`: plays to the end, which takes a while.
- `tools/trial.sh <version>`: builds a trial app that installs beside the real one.
- `tools/release.ps1 <version> "<notes>"`: builds and publishes a release.
