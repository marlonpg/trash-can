# The Tower Studio's local helper (AI art jobs, smoke test, build files)

Items are made in the **Tower Studio**, the game server's admin page:
**http://localhost:7780/admin/#items** (Items tab; see [`server/README.md`](../server/README.md)). The studio owns the
items (MySQL `game_data`). This local app is its helper on the dev PC: it does what needs this PC's tools and files.

```
double-click backoffice/start.cmd        (or: python backoffice/server.py --open)
→ listens on http://127.0.0.1:8765 and opens the studio
```

Python 3.11+ standard library only, nothing to install. It only listens on `127.0.0.1`, and answers the studio's page
(any `localhost` origin) through CORS.

## What it does for the studio

| Studio button | What happens here | Tool |
|---|---|---|
| **Generate concept (AI)** | Claude draws a 128 px pixel-art concept → `media/<id>/concept.png` | Claude Code + LibreSprite MCP |
| **Upload concept** | your own PNG → `media/<id>/concept.png` | |
| **✦ Forge it / Send** (the AI Forge) | the first message builds the model (below); each next one is a *refine* job that continues the same Claude Code session (`--resume <session>`, prompt `prompts/refine.md`). Every finished build is a version in `data/versions/<id>/<n>/` (model, icon, previews, a copy of `build_items.py`/`body_gear.py`, `meta.json`); **Go back** restores one (refused if `art/scripts` changed since the version in use). Claude's last line `CARD: ...` becomes the suggested item-card text | Claude Code + Blender MCP |
| **Build 3D model (AI)** | Claude reads `art/README.md`, writes the item's builder in `art/scripts/build_items.py` (weapons, helmets) or `body_gear.py` (armor, gloves, pants, boots, jewelry), exports `assets/models/items/<model>.glb` and the inventory icon, then the previews run | Claude Code + Blender MCP |
| **Re-render previews** | the hero wearing it (game camera + front) → `media/<id>/preview_*.png` | Blender (no AI) |
| **Run smoke test** | the game's headless test suite | Godot |
| **Export for the build** (Items) | writes `data/items.json`, `server/src/main/resources/items.json` and `data/catalog.json` | |
| **Export for the build** (Monsters) | writes `data/monsters.json` and `server/src/main/resources/monsters.json` | |
| the 3D viewers, icons, previews | serves `assets/` (`/game/...`) and `media/` | |

Feedback for a job ("blade longer, darker wood") goes in the studio's feedback line before you start it. Each job
sends the item as the studio has it; this helper keeps a copy (`data/backoffice.db`) so its jobs know what to draw.

The helper never commits: review the changes (`art/scripts`, `assets/`, `data/*.json`) and commit them yourself,
after the smoke test is green.

## Where things live

| File | What | In git |
|---|---|---|
| `data/items.json` (project root) | what the **game** loads: the items in the game (written by the studio's Export) | yes |
| `backoffice/data/catalog.json` | every item including drafts, art briefs and notes; the studio's **Import drafts** reads it into a fresh database | yes |
| `backoffice/data/backoffice.db` | the helper's working copy and its job history; rebuilt from `catalog.json` when missing | no |
| `backoffice/data/logs/<job>.log` | job logs (shown in the studio) | no |
| `backoffice/media/<id>/` | concept and preview images | yes |
| `backoffice/prompts/*.md` | the instructions given to Claude for concept and model jobs: tune them here | yes |

## What it needs

Shown as green/red chips in the studio's Art box:

- **claude**: the Claude Code CLI on the PATH (or `CLAUDE_EXE`). AI jobs run `claude -p` from the repo root with
  only the MCP servers of `.mcp.json` and a short tool allow-list (no shell). Each job shows its cost.
- **blender**: Blender 5.3 (`BLENDER_EXE`). A Blender window with the Tower Bridge add-on is used if open, otherwise
  a headless Blender starts and stops with the helper.
- **libresprite**: LibreSprite (`LIBRESPRITE_EXE`) and the `libresprite` server in `.mcp.json`.
- **godot**: Godot 4.8 console exe (`GODOT_EXE`) for the smoke test.

Jobs run one at a time (they share Blender). Sets and slots come from `scripts/game_data.gd` (`SETS`, `SLOTS`;
`Items.java` mirrors them); a new set or slot is still added in code.

## API (what the studio calls)

`GET /api/meta` (tools) · `GET /api/items` (the catalog, for Import drafts) ·
`GET /api/art/<id>?model=<model>` (its art files and jobs) ·
`POST /api/items/<id>/{concept|model|refine|preview}` (body `{"item": {...}, "notes": "..."}`) ·
`POST /api/items/<id>/restore` (body `{"version": n}`) · `GET /versions/<id>/<n>/<file>` ·
`POST /api/items/<id>/sync` (body `{"item": {...}}`) · `POST /api/items/<id>/concept-upload` (PNG body) ·
`GET /api/jobs?item=<id>` · `GET /api/jobs/<n>/log` · `POST /api/jobs/<n>/cancel` · `POST /api/jobs/smoke` ·
`POST /api/game-data/items` (body: the studio's `items/export`) · `POST /api/game-data/monsters` (body `{"monsters": [...]}`) ·
`POST /api/game-data/loot` (body: the studio's `loot/export`)
