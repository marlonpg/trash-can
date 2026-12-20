# Backoffice: the item workshop

A local web app to register the game's items, generate their concept art and 3D models with AI,
check them on the hero, and publish them into the game.

```
double-click backoffice/start.cmd        (or: python backoffice/server.py --open)
→ http://127.0.0.1:8765
```

Python 3.11+ standard library only, nothing to install. It only listens on `127.0.0.1`.

## The flow for one item

| Step | What happens | Tool |
|---|---|---|
| **1. Register** | `+ New item`: id, name, slot, damage or armor, set, min. level, description (shown on the item card in game), art brief (what it looks like) | the form |
| **2. Concept** | **Generate (AI)**: Claude draws a 128 px pixel-art concept → `media/<id>/concept.png`. Or **Upload PNG** your own (e.g. from the AI-model PC). | Claude Code + LibreSprite MCP |
| **3. 3D model** | **Build model (AI)**: Claude reads `art/README.md`, writes the item's builder in `art/scripts/build_items.py` (weapons, helmets) or `body_gear.py` (armor, gloves, pants, boots, jewelry), exports `assets/models/items/<model>.glb` and the inventory icon. | Claude Code + Blender MCP |
| **4. Check** | Turn the model in the 3D viewer; previews of the hero wearing it (game camera + front) are rendered right after the model job, or with **Re-render previews**. Not happy? Write feedback ("blade longer, darker wood") and run step 2 or 3 again. | Blender (no AI) |
| **5. Publish** | **Publish to game** writes the item into `data/items.json`, which the game loads (`GameData.ITEM_BASES`). It drops and sells from then on. Blocked until it has a model, icon, stat and description. | |
| **6. Test** | **Run smoke test** (top right) runs the game's headless test suite. | Godot |

Statuses: `idea → concept → modeled → published`. A published item that you edit shows **changed**
until you press **Update in game**.

## Where things live

| File | What | In git |
|---|---|---|
| `data/items.json` (project root) | what the **game** loads: published items only | yes |
| `backoffice/data/catalog.json` | every item including drafts, art briefs and notes (text mirror of the database) | yes |
| `backoffice/data/backoffice.db` | the working SQLite database; rebuilt from `catalog.json` when missing | no |
| `backoffice/data/logs/<job>.log` | job logs | no |
| `backoffice/media/<id>/` | concept and preview images | yes |
| `backoffice/prompts/*.md` | the instructions given to Claude for concept and model jobs: tune them here | yes |

The backoffice never commits: review the changes (`art/scripts`, `assets/`, `data/items.json`)
and commit them yourself, after the smoke test is green.

## What it needs

Shown as green/red chips in the header:

- **claude**: the Claude Code CLI on the PATH (or `CLAUDE_EXE`). AI jobs run
  `claude -p` from the repo root with only the MCP servers of `.mcp.json` and a short tool
  allow-list (no shell). Each job shows its cost.
- **blender**: Blender 5.3 (`BLENDER_EXE`). A Blender window with the Tower Bridge add-on is used
  if open, otherwise a headless Blender starts and stops with the server.
- **libresprite**: LibreSprite (`LIBRESPRITE_EXE`) and the `libresprite` server in `.mcp.json`.
- **godot**: Godot 4.8 console exe (`GODOT_EXE`) for the smoke test.

Jobs run one at a time (they share Blender). Sets and slots come from `scripts/game_data.gd`
(`SETS`, `SLOTS`); a new set or slot is still added there.

## API (for scripts)

`GET /api/meta` · `GET /api/items` · `GET|PUT|DELETE /api/items/<id>` · `POST /api/items` ·
`POST /api/items/<id>/{concept|model|preview}` (body `{"notes": "..."}`) ·
`POST /api/items/<id>/concept-upload` (PNG body) · `POST /api/items/<id>/{publish|unpublish}` ·
`GET /api/jobs?item=<id>` · `GET /api/jobs/<n>/log` · `POST /api/jobs/<n>/cancel` · `POST /api/jobs/smoke`

**Local helper of the Tower Studio** (the game server's admin page, http://localhost:7780/admin/): while this
app runs, the studio shows 3D models from `/game/models/...` (CORS is allowed for localhost pages only) and its
"Export for the build" calls `POST /api/game-data/monsters` (body `{"monsters": [...]}`), which writes
`data/monsters.json` and `server/src/main/resources/monsters.json`.
