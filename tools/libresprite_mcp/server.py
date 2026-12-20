"""MCP server that lets Claude Code create pixel-art assets for the tower game with LibreSprite.

LibreSprite has no persistent addon API like Blender's bpy socket, so each tool call spawns
`libresprite.exe`. By default it runs with --batch (no window); pass ui=True to open the
LibreSprite UI so you can watch the script run. Local only, no telemetry.

Scripts use LibreSprite's built-in JavaScript engine. Batch-mode gotcha: there is no
"active cel" without the UI, so `app.activeImage` is null; get the image from the sprite
instead (`app.activeSprite.layer(0).cel(0).image`). `app.command.NewFile` also crashes in
batch mode -- use the `new_sprite` tool here to make a blank PNG, then open it.

  * app.activeSprite        .width .height .layerCount .layer(i).cel(frame).image
  * image                   .getPixel(x,y) .putPixel(x,y,c) .getImageData() .putImageData(d)
                            .getPNGData() .width .height
  * app.pixelColor          .rgba(r,g,b,a) .rgbaR(c) .rgbaG .rgbaB .rgbaA
  * app.open(path)          open a file
  * console.log(...)        reaches stdout -> returned by execute_script
"""

import json
import os
import subprocess
import tempfile
from pathlib import Path

from mcp.server.mcpserver import Image, MCPServer

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent.parent  # trash-can/
LIBRESPRITE = os.environ.get(
    "LIBRESPRITE_EXE", r"C:\Program Files\LibreSprite\libresprite.exe")
PREVIEW_DIR = Path(tempfile.gettempdir()) / "tower_libresprite_previews"

mcp = MCPServer(
    "libresprite",
    instructions=(
        "Build 2D pixel-art assets (item icons, sprites, tilesets) for the tower game "
        "(Godot 4, dark Amazon jungle, Diablo-1 mood) with LibreSprite. Typical flow: "
        "new_sprite(width, height, path) to make a blank PNG, then execute_script(code, "
        "input=path, save_as=path) to draw into it. In batch mode app.activeImage is null, "
        "so get the image via app.activeSprite.layer(0).cel(0).image, and app.pixelColor for "
        "rgba(r,g,b,a). console.log output is returned. Each call spawns libresprite.exe in "
        "batch mode (set ui=true on execute_script to watch it in a window). Export icons to "
        "tower-game-project/assets/icons/items/ at 64x64 or 96x96 PNG. Relative paths are "
        "relative to trash-can/."
    ),
)


# --------------------------------------------------------------------------- helpers

def _resolve(path: str) -> str:
    """Make a project-relative path absolute, without touching an already-absolute one."""
    p = Path(path)
    if not p.is_absolute():
        p = PROJECT / p
    return str(p.resolve())


def _run(args: list[str], timeout: float = 120) -> dict:
    if not Path(LIBRESPRITE).exists():
        return {"ok": False, "returncode": -1, "stdout": "", "stderr": "",
                "error": f"LibreSprite not found at {LIBRESPRITE}; set LIBRESPRITE_EXE."}
    try:
        proc = subprocess.run(
            [LIBRESPRITE, *args],
            capture_output=True, text=True, timeout=timeout,
            creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
    except subprocess.TimeoutExpired:
        return {"ok": False, "returncode": -1, "stdout": "", "stderr": "",
                "error": f"libresprite.exe timed out after {timeout}s"}
    return {
        "ok": proc.returncode == 0,
        "returncode": proc.returncode,
        "stdout": (proc.stdout or "").strip(),
        "stderr": (proc.stderr or "").strip(),
    }


def _format(result: dict) -> str:
    parts = []
    if result.get("stdout"):
        parts.append(result["stdout"])
    if result.get("stderr"):
        parts.append("STDERR:\n" + result["stderr"])
    if not result.get("ok"):
        parts.append(f"ERROR rc={result.get('returncode')} {result.get('error', '')}".rstrip())
    return "\n".join(parts) or "ok"


def _write_tmp(code: str, label: str) -> Path:
    fd, name = tempfile.mkstemp(suffix=".js", prefix=f"libresprite_{label}_")
    os.close(fd)
    path = Path(name)
    path.write_text(code, encoding="utf-8")
    return path


def _write_blank_png(path: str, width: int, height: int) -> int:
    """Write a width x height fully-transparent RGBA PNG using stdlib only."""
    import struct
    import zlib
    def chunk(tag: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(tag + data) & 0xffffffff
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", crc)
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)  # 8-bit RGBA
    row = b"\x00" + b"\x00" * (4 * width)
    idat = zlib.compress(row * height, 9)
    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", ihdr)
           + chunk(b"IDAT", idat)
           + chunk(b"IEND", b""))
    Path(path).write_bytes(png)
    return len(png)


# --------------------------------------------------------------------------- tools

@mcp.tool()
def libresprite_status() -> str:
    """Report the LibreSprite binary path and version."""
    result = _run(["--version"], timeout=15)
    return f"binary: {LIBRESPRITE}\n" + _format(result)


@mcp.tool()
def new_sprite(width: int, height: int, output: str) -> str:
    """Write a blank transparent width x height RGBA PNG at `output` (relative to trash-can/).

    Workaround for `app.command.NewFile` crashing in batch mode. Pair with execute_script's
    `input=` to open the blank and paint into it, then `save_as=` to write the result."""
    if width < 1 or height < 1 or width > 4096 or height > 4096:
        return f"ERROR: width/height out of range 1..4096 (got {width}x{height})"
    out = _resolve(output)
    Path(out).parent.mkdir(parents=True, exist_ok=True)
    size = _write_blank_png(out, width, height)
    return f"wrote blank {width}x{height} RGBA -> {out} ({size} bytes)"


@mcp.tool()
def execute_script(
    code: str,
    input: str = "",
    save_as: str = "",
    ui: bool = False,
    timeout: float = 120.0,
) -> str:
    """Run JavaScript inside LibreSprite. Each call starts a fresh LibreSprite process.

    code:    the JavaScript source. Use `console.log(...)` to return text. In batch mode
             app.activeImage is null, so use `app.activeSprite.layer(0).cel(0).image` to get
             the image, and `app.pixelColor.rgba(r,g,b,a)` for colors.
    input:   optional path to a sprite file to open before the script runs (relative to
             trash-can/). Needed to have an active sprite -- `app.command.NewFile` crashes
             in batch mode; use the `new_sprite` tool to make a blank first.
    save_as: optional path to write the active document to after the script ends (relative
             to trash-can/). Format is chosen by the extension (.png, .ase, .aseprite, .gif).
    ui:      if True, open the LibreSprite window so the run is watchable (slower).
             Default is headless --batch.
    timeout: seconds before the process is killed (default 120)."""
    script = _write_tmp(code, "exec")
    cli: list[str] = []
    if not ui:
        cli.append("--batch")
    if input:
        cli.append(_resolve(input))
    cli += ["--script", str(script)]
    if save_as:
        out = _resolve(save_as)
        Path(out).parent.mkdir(parents=True, exist_ok=True)
        cli += ["--save-as", out]
    try:
        return _format(_run(cli, timeout=timeout))
    finally:
        try:
            script.unlink()
        except OSError:
            pass


@mcp.tool()
def export_png(input: str, output: str, scale: int = 1) -> str:
    """Export a sprite file (.ase / .aseprite / .png / .gif / ...) to a PNG.

    input / output paths are relative to trash-can/. scale > 1 upsizes with
    nearest-neighbor (useful for previewing tiny icons at a readable size)."""
    out = _resolve(output)
    Path(out).parent.mkdir(parents=True, exist_ok=True)
    args = ["--batch", _resolve(input)]
    if scale > 1:
        args += ["--scale", str(scale)]
    args += ["--save-as", out]
    result = _run(args)
    if result.get("ok"):
        size = Path(out).stat().st_size if Path(out).exists() else 0
        return _format(result) + f"\nwrote {out} ({size} bytes)"
    return _format(result)


@mcp.tool()
def export_spritesheet(
    input: str,
    sheet: str,
    data: str = "",
    sheet_type: str = "packed",
    sheet_width: int = 0,
    sheet_height: int = 0,
    shape_padding: int = 0,
    inner_padding: int = 0,
    border_padding: int = 0,
    split_layers: bool = False,
    frame_tag: str = "",
    ignore_empty: bool = False,
    trim: bool = False,
) -> str:
    """Pack a sprite's frames into a sprite-sheet PNG (optionally with a JSON metadata file).

    sheet_type: packed | horizontal | vertical | rows | columns.
    sheet_width / sheet_height: pin a dimension (used with rows/columns).
    data: optional path to a JSON metadata file (json-hash format).
    frame_tag: only export frames in a named tag (animation clip).
    split_layers: treat each layer as its own frame set in the sheet.
    Paths are relative to trash-can/."""
    args = ["--batch"]
    if split_layers:
        args.append("--split-layers")
    args.append(_resolve(input))
    sheet_path = _resolve(sheet)
    Path(sheet_path).parent.mkdir(parents=True, exist_ok=True)
    args += ["--sheet", sheet_path, "--sheet-type", sheet_type]
    if sheet_width:
        args += ["--sheet-width", str(sheet_width)]
    if sheet_height:
        args += ["--sheet-height", str(sheet_height)]
    if border_padding:
        args += ["--border-padding", str(border_padding)]
    if shape_padding:
        args += ["--shape-padding", str(shape_padding)]
    if inner_padding:
        args += ["--inner-padding", str(inner_padding)]
    if frame_tag:
        args += ["--frame-tag", frame_tag]
    if ignore_empty:
        args.append("--ignore-empty")
    if trim:
        args.append("--trim")
    if data:
        data_path = _resolve(data)
        Path(data_path).parent.mkdir(parents=True, exist_ok=True)
        args += ["--data", data_path, "--format", "json-hash"]
    return _format(_run(args))


@mcp.tool()
def get_sprite_info(path: str) -> str:
    """List size, layer count, and palette size of a sprite file (relative to trash-can/)."""
    code = r"""
(function(){
    const s = app.activeSprite;
    if (!s) { console.log(JSON.stringify({error: "no active sprite"})); return; }
    const info = { width: s.width, height: s.height, layerCount: s.layerCount, layers: [] };
    for (let i = 0; i < s.layerCount; ++i) {
        const L = s.layer(i);
        info.layers.push(L && L.name ? L.name : ("layer_" + i));
    }
    console.log(JSON.stringify(info, null, 2));
})();
"""
    script = _write_tmp(code, "info")
    try:
        return _format(_run(["--batch", _resolve(path), "--script", str(script)]))
    finally:
        try:
            script.unlink()
        except OSError:
            pass


if __name__ == "__main__":
    mcp.run()
