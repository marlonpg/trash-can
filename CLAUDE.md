# Instructions for Claude

## Git
- Never add Claude as a co-author. No `Co-Authored-By: Claude ...` trailer in commit messages,
  and no "Generated with Claude Code" line in pull request descriptions.
  Commits are authored by the repo owner only.

## tower-game-project
- Godot 4.8 mobile game (dark Amazon tower ARPG). See `tower-game-project/README.md`
  and `tower-game-project/DESIGN_IDEAS.md`.
- Before committing, run the headless smoke test (must be all green):
  `godot --headless --path tower-game-project -s res://tests/smoke_test.gd`
