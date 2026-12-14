# Blender MCP (Tower Bridge)

Lets Claude Code build 3D models in Blender and export them to Godot. It is small and local:
it only listens on `127.0.0.1:9877`, has no telemetry and no paid services.

```
Claude Code ──MCP (stdio)──> server.py ──JSON over 127.0.0.1:9877──> bridge.py inside Blender
```

- **Blender window open** (with the add-on enabled): you watch the models being built live.
- **No Blender open**: `server.py` starts Blender headless by itself and closes it at the end.

## Tools

| Tool | What it does |
|---|---|
| `blender_status` | Blender version, window or headless, open file |
| `execute_blender_code` | Runs Python (`bpy`, `bmesh`, `mathutils`) in Blender |
| `get_scene_info` | Objects, sizes, vertex counts, materials |
| `render_preview` | Renders a picture (views: iso, game, front, back, left, right, top) |
| `export_glb` | Exports `.glb` for Godot, e.g. `assets/models/jaguar.glb` |
| `save_blend` / `open_blend` | Saves or opens the `.blend` source, e.g. `art/jaguar.blend` |
| `reset_scene` | Empty scene (discards unsaved work in the window) |

Relative paths are relative to `tower-game-project/`.

## Setup (already done on the dev PC)

```bash
cd tower-game-project/tools/blender_mcp
python -m venv .venv
.venv/Scripts/python -m pip install mcp
# registered in the repo's .mcp.json:
claude mcp add blender --scope project -- <abs>/.venv/Scripts/python.exe <abs>/server.py
```

The add-on: copy `bridge.py` to
`%APPDATA%\Blender Foundation\Blender\5.3\scripts\addons\tower_bridge.py` and enable
"Tower Bridge (Claude MCP)" in Edit > Preferences > Add-ons. After you change `bridge.py`,
copy it again. Set `BLENDER_EXE` if Blender is not in
`C:\Program Files\Blender Foundation\Blender 5.3\`.
