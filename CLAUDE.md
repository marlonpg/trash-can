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

## 3D models (Blender MCP)
- The `blender` MCP server (`.mcp.json` -> `tower-game-project/tools/blender_mcp/`) drives
  Blender 5.3: write bpy code, check `render_preview` (use view `game` for the in-game angle),
  then `export_glb` to `assets/models/<name>.glb` and `save_blend` to `art/<name>.blend`.
- Style: low-poly, dark Amazon jungle, Diablo-1 mood; 1 Blender unit = 1 m, hero ~1.8 m.
- Models are built by scripts in `tower-game-project/art/scripts/` (edit the script, re-run it,
  re-export), e.g. the hero: `build_hero.py` then `rig_hero.py` -> `assets/models/hero.glb`
  with actions Idle, Run, Attack, Hit, Die. Blender faces -Y = Godot +Z (the `_visual` forward).
- If `bridge.py` changes, re-copy it to
  `%APPDATA%\Blender Foundation\Blender\5.3\scripts\addons\tower_bridge.py`.
