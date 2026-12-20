# LibreSprite MCP

Lets Claude Code create pixel-art assets in LibreSprite for the tower game. Local only:
it just spawns `libresprite.exe` on this PC, has no telemetry and no paid services.

```
Claude Code ──MCP (stdio)──> server.py ──subprocess──> libresprite.exe --batch --script …
```

Unlike the Blender MCP, LibreSprite has no persistent addon API, so each tool call starts a
fresh `libresprite.exe`. By default it runs headless (`--batch`); pass `ui=true` on
`execute_script` to open a window and watch it work.

## Tools

| Tool | What it does |
|---|---|
| `libresprite_status` | LibreSprite path and version |
| `new_sprite` | Write a blank transparent RGBA PNG at the given size and path (pure Python, no LibreSprite). Starting point for `execute_script`, since `app.command.NewFile` crashes in batch mode. |
| `execute_script` | Runs JavaScript in LibreSprite. Optional `input` opens a sprite file first; optional `save_as` exports the active doc after; `ui=true` opens a window. |
| `export_png` | Open a sprite file and save it as PNG (with optional nearest-neighbor `scale`) |
| `export_spritesheet` | Pack frames into a sheet PNG (+ optional `.json` metadata). Honors packed / horizontal / vertical / rows / columns, paddings, trim, frame tags, split layers. |
| `get_sprite_info` | Size, layer count and layer names of a sprite file |

Relative paths are relative to `trash-can/` (the repo root).

## Batch-mode gotchas

These cost me an evening — don't repeat them:

1. **`app.activeImage` is `null` in batch mode.** No GUI = no "active cel". Get the image
   from the sprite directly: `app.activeSprite.layer(0).cel(0).image`.
2. **`app.command.NewFile` segfaults in batch mode.** Use the `new_sprite` MCP tool to drop
   a blank PNG on disk, then `execute_script(input=…)` to paint into it.
3. **Dialogs don't work in batch** (`app.createDialog`, anything that awaits user input).
   Pass `ui=true` on `execute_script` if you really need them.
4. **`--save-as` writes the *last* document opened.** Script runs, then save-as fires, so
   mutations in the script land in the output.

## LibreSprite JS API cheatsheet

```js
// sprite + image (batch mode)
const sp  = app.activeSprite;              // .width .height .layerCount .layer(i).cel(f)
const img = sp.layer(0).cel(0).image;      // use this, NOT app.activeImage

// pixel I/O
const c = app.pixelColor;
img.putPixel(x, y, c.rgba(255, 128, 0, 255));
const px = img.getPixel(x, y);
const r = c.rgbaR(px), g = c.rgbaG(px), b = c.rgbaB(px), a = c.rgbaA(px);

// bulk pixel data (RGBA bytes)
const data = img.getImageData();
// … mutate data …
img.putImageData(data);

// text out to Claude
console.log(JSON.stringify({ wrote: sp.width + "x" + sp.height }));
```

## Setup

The server reuses the Blender MCP's Python venv (same `mcp 2.3.0` SDK). Register it in
the repo's `.mcp.json`:

```jsonc
{
  "mcpServers": {
    "libresprite": {
      "type": "stdio",
      "command": "C:/Users/gamba/Documents/github/trash-can/tower-game-project/tools/blender_mcp/.venv/Scripts/python.exe",
      "args": ["C:/Users/gamba/Documents/github/trash-can/tools/libresprite_mcp/server.py"],
      "env": {}
    }
  }
}
```

Set `LIBRESPRITE_EXE` if LibreSprite is not in `C:\Program Files\LibreSprite\libresprite.exe`.

## Example (programmatic bone-ring icon)

Two MCP calls. First carve a blank 64x64 canvas:

```
new_sprite(64, 64, "tower-game-project/assets/icons/items/anel_osso.png")
```

Then paint it:

```
execute_script(
  input = "tower-game-project/assets/icons/items/anel_osso.png",
  save_as = "tower-game-project/assets/icons/items/anel_osso.png",
  code = `
    const sp  = app.activeSprite;
    const img = sp.layer(0).cel(0).image;
    const c   = app.pixelColor;

    const bg   = c.rgba(18, 28, 20, 255);
    const bone = c.rgba(232, 220, 190, 255);
    const dark = c.rgba(120, 100, 70, 255);

    for (let y = 0; y < sp.height; ++y)
      for (let x = 0; x < sp.width; ++x)
        img.putPixel(x, y, bg);

    const cx = 32, cy = 32, r1 = 20, r2 = 14;
    for (let y = 0; y < sp.height; ++y)
      for (let x = 0; x < sp.width; ++x) {
        const dx = x - cx, dy = y - cy;
        const d  = Math.sqrt(dx*dx + dy*dy);
        if (d <= r1 && d >= r2)
          img.putPixel(x, y, d >= r1 - 1 ? dark : bone);
      }
    console.log("ring drawn");
  `,
)
```
