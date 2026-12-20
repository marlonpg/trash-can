# Instructions for Claude

## Git
- Never add Claude as a co-author. No `Co-Authored-By: Claude ...` trailer in commit messages,
  and no "Generated with Claude Code" line in pull request descriptions.
  Commits are authored by the repo owner only.

## tower-game-project
- Godot 4.8 mobile game (dark Amazon tower ARPG). See `tower-game-project/README.md`,
  `tower-game-project/DESIGN_IDEAS.md` and `tower-game-project/BALANCE.md` (all formulas: XP curve,
  attributes, monster levels, loot, hardcore death, vault; keep it in sync with `game_data.gd`).
- Hardcore: dying leaves everything carried on that floor (recoverable once); the vault in the camp
  is the only safe storage.
- Floors follow the Amazon fauna design: 1 bullet ants + Tityus; 2 armadeira/coral + jararaca;
  3 flooded (piranha, poraquê) + sucuri; 4 bees + jacaré-açu elite + onça; 5 Curupira.
  Each floor's boss carries the key. Venom only where the real animal has it.
- Before committing, run the headless smoke test (must be all green):
  `godot --headless --path tower-game-project -s res://tests/smoke_test.gd`
- Online (MMO): Java server in `tower-game-project/server/` (see its README; the user chose all-Java,
  Vampire Raiders style, MySQL in Docker). Phase 1 = accounts, characters, shared camp. Phase 2 = all 5 floors
  run by the server (`FloorSim`, `FloorPlan`, `Maze`/`WildsGen`/`Terrain`, `Monster`; the game shows them via `net_*`).
  **Floors are data**: `FloorDef` JSON in MySQL `game_data` (defaults `server/src/main/resources/floors/`), edited in the
  map editor (`admin/AdminServer.java` + `resources/admin/`, http://localhost:7780/admin/). Keep new floor features
  data-driven (fields in `FloorDef`, editor support) rather than hard-coded per floor. Each floor has fixed maps
  (`variants`: checked seeds or hand-made maps; climbs pick one). Every map must pass `FloorBook.problems` (hero-size
  reachability against the real colliders); `WildsGen` mirrors `wilds_generator.gd` (incl. `MIN_PATH`): keep in sync.
  **Monsters are data** too: `data/monsters.json` (= `server/src/main/resources/monsters.json`, must stay equal), edited in
  the Tower Studio's Monsters tab (`admin/MonsterTools.java`, `resources/admin/monsters.js`; edits in `game_data`
  `monster/<id>`, exported to the file for builds via the local helper `backoffice/server.py`). Add new monster
  features as fields (`MonsterType` + `GameData` + studio form), not per-monster code. **Items are data** the same
  way: `data/items.json` (= `server/src/main/resources/items.json`), edited in the Items tab (`admin/ItemTools.java`,
  `resources/admin/items.js`; edits in `game_data` `item/<id>`, `Items.load`): draft -> in the game -> retired; a
  published item is never removed nor changes slot (bags would break). The game learns studio items via `items` in
  welcome/char/floor (`GameData.learn_items`). AI art jobs run in the local helper (`backoffice/`): the Items tab's **AI Forge** is a
  conversation with Claude Code + Blender MCP (refines `--resume` the item's session; each result is a version in
  `backoffice/data/versions/`, restorable). Studio dialogs/toasts are `ui.js` (`uiDialog`, `uiConfirm`, `status`):
  never use the browser's prompt/confirm/alert; keep the studio responsive (`editor.css` media queries). **Loot is data**:
  `data/loot.json` (= `server/src/main/resources/loot.json`): rarity chances, gold, loot tables (incl. `chest`),
  champion extras, jewel weights, precious jewels, upgrades; `game/Loot.java` + `game_data.gd` (LOOT), edited in the
  Loot tab (`admin/LootTools.java`, `resources/admin/loot.js`, doc `loot`) with a drop simulator. The studio's tabs:
  Maps, Monsters, Items, Loot, Players (support: `admin/PlayerTools.java`, `players.js`; every change is a server
  action via `World.supportEdit`, needs a reason and goes to `support_log`), Live (dashboard: `util/Metrics.java` counters + `admin/LiveTools.java`,
  `live.js`; count new events with `Metrics.count`, cheap enough for the game loop).
  **Server authority is the priority (anti-cheat)**: the server owns the character (`game/Character.java` =
  `game_state.gd`, `game/Items.java` = the item parts of `game_data.gd`), rolls the loot and checks pickups;
  the client only sends actions (`act`, `pick`) and never its save. Any new feature that changes the character
  online must be a server action. Formulas in
  `server/.../game/Rules.java`, `HeroStats.java`, `Items.java`, `Character.java` mirror the GDScript: keep in sync. When touching it: `cd server && ./mvnw test`, and
  with `docker compose up -d` running, `tests/online_test.gd` (must be all green). Re-run
  `tools/export_walk_map.gd` after changing `camp.gd`.

## 3D models (Blender MCP)
- The `blender` MCP server (`.mcp.json` -> `tower-game-project/tools/blender_mcp/`) drives
  Blender 5.3: write bpy code, check `render_preview` (use view `game` for the in-game angle),
  then `export_glb` to `assets/models/<name>.glb` and `save_blend` to `art/<name>.blend`.
- Style: low-poly, dark Amazon jungle, Diablo-1 mood; 1 Blender unit = 1 m, hero ~1.8 m.
- Models are built by scripts in `tower-game-project/art/scripts/` (edit the script, re-run it,
  re-export) through `make_models.py` (`make_all`, `make_items`, `preview`, `lineup`).
  Read `tower-game-project/art/README.md` first: item/socket conventions and how to add items
  and equipment slots. Blender faces -Y = Godot +Z (the `_visual` forward).
- Equipment must show on the character (Mu Online style): every item base in
  `GameData.ITEM_BASES` needs a model; the smoke test fails if one is missing.
- Camera: 45 degree yaw (diamond map like Mu Online) with a Diablo 3-like tilt (~55 degrees
  down, close, perspective). The user rejected the no-yaw "square" view; keep the diagonal.
- If `bridge.py` changes, re-copy it to
  `%APPDATA%\Blender Foundation\Blender\5.3\scripts\addons\tower_bridge.py`.
