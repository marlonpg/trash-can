"""Tower Bridge: lets Claude Code drive Blender through a local socket.

Two ways to run it:
  * As an add-on inside the Blender window (Edit > Preferences > Add-ons > Install from Disk).
    It starts listening as soon as it is enabled, so you can watch the models being built.
  * Headless: blender -b --python bridge.py   (server.py does this by itself when no Blender
    window is listening).

It only listens on 127.0.0.1 (this PC), sends nothing to the internet and has no telemetry.
Protocol: one JSON request per line -> one JSON reply per line.
"""

bl_info = {
    "name": "Tower Bridge (Claude MCP)",
    "author": "tower-game-project",
    "version": (1, 0, 0),
    "blender": (4, 2, 0),
    "location": "Starts automatically (127.0.0.1:9877)",
    "description": "Local socket so Claude Code can build models in this Blender",
    "category": "System",
}

import contextlib
import io
import json
import math
import os
import queue
import socket
import threading
import traceback

import bpy

HOST = "127.0.0.1"
PORT = int(os.environ.get("TOWER_BLENDER_PORT", "9877"))
MAX_TEXT = 20000

_namespace: dict = {}
_jobs: "queue.Queue" = queue.Queue()
_listener = None
_stop = threading.Event()


# --------------------------------------------------------------------------- commands

def _jsonable(value):
    try:
        json.dumps(value)
        return value
    except TypeError:
        return repr(value)


def cmd_ping(_args):
    return {
        "blender": bpy.app.version_string,
        "mode": "headless" if bpy.app.background else "window",
        "file": bpy.data.filepath or "(unsaved)",
    }


def cmd_exec(args):
    if not _namespace:
        import bmesh
        import mathutils
        _namespace.update({"bpy": bpy, "bmesh": bmesh, "mathutils": mathutils, "math": math})
    _namespace.pop("result", None)
    out = io.StringIO()
    try:
        with contextlib.redirect_stdout(out):
            exec(compile(args["code"], "<claude>", "exec"), _namespace)
    except Exception:
        return {"ok": False, "stdout": out.getvalue()[-MAX_TEXT:], "error": traceback.format_exc()[-8000:]}
    return {"ok": True, "stdout": out.getvalue()[-MAX_TEXT:], "result": _jsonable(_namespace.get("result"))}


def cmd_scene_info(_args):
    objects = []
    for ob in bpy.context.scene.objects:
        entry = {
            "name": ob.name,
            "type": ob.type,
            "location": [round(v, 3) for v in ob.location],
            "dimensions": [round(v, 3) for v in ob.dimensions],
            "visible": ob.visible_get(),
        }
        if ob.parent:
            entry["parent"] = ob.parent.name
        if ob.type == "MESH":
            entry["verts"] = len(ob.data.vertices)
            entry["faces"] = len(ob.data.polygons)
            entry["materials"] = [m.name for m in ob.data.materials if m]
            entry["modifiers"] = [m.type for m in ob.modifiers]
        objects.append(entry)
    return {
        "scene": bpy.context.scene.name,
        "file": bpy.data.filepath or "(unsaved)",
        "objects": objects,
        "materials": [m.name for m in bpy.data.materials],
        "actions": [a.name for a in bpy.data.actions],
    }


def cmd_reset(_args):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    _namespace.clear()
    return {"ok": True}


_VIEWS = {
    "front": (0.0, -1.0, 0.12),
    "back": (0.0, 1.0, 0.12),
    "left": (-1.0, 0.0, 0.12),
    "right": (1.0, 0.0, 0.12),
    "top": (0.0, -0.001, 1.0),
    "iso": (1.0, -1.0, 0.85),
    # the in-game camera: 45 degree yaw (diamond, like Mu Online), looking down 55 degrees
    "game": (math.sin(math.pi / 4) * math.cos(math.radians(55)),
             -math.cos(math.pi / 4) * math.cos(math.radians(55)),
             math.sin(math.radians(55))),
}


def _bounds(objects):
    from mathutils import Vector
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for ob in objects:
        for corner in ob.bound_box:
            w = ob.matrix_world @ Vector(corner)
            lo = Vector(map(min, lo, w))
            hi = Vector(map(max, hi, w))
    return lo, hi


def cmd_render(args):
    """Render a preview from a temporary orthographic camera framing every visible mesh."""
    from mathutils import Vector
    scene = bpy.context.scene
    meshes = [o for o in scene.objects if o.type in {"MESH", "CURVE", "SURFACE", "META", "FONT"} and o.visible_get()]
    if not meshes:
        return {"ok": False, "error": "Nothing visible to render."}
    view = args.get("view", "iso")
    size = int(args.get("size", 768))
    path = args["path"]
    lo, hi = _bounds(meshes)
    center = (lo + hi) / 2
    radius = max((hi - lo).length / 2, 0.01)
    direction = Vector(_VIEWS.get(view, _VIEWS["iso"])).normalized()

    cam_data = bpy.data.cameras.new("_preview_cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = radius * 2.1
    cam_data.clip_end = radius * 10 + 100
    cam = bpy.data.objects.new("_preview_cam", cam_data)
    scene.collection.objects.link(cam)
    cam.location = center + direction * (radius * 4 + 1)
    cam.rotation_euler = (-direction).to_track_quat("-Z", "Y").to_euler()

    r = scene.render
    saved = (scene.camera, r.engine, r.resolution_x, r.resolution_y, r.resolution_percentage,
             r.filepath, r.image_settings.file_format, r.film_transparent)
    try:
        scene.camera = cam
        engine = args.get("engine", "workbench")
        r.engine = "BLENDER_EEVEE" if engine == "eevee" else "BLENDER_WORKBENCH"
        if r.engine == "BLENDER_WORKBENCH":
            shading = scene.display.shading
            shading.light = "STUDIO"
            shading.color_type = "MATERIAL"
            shading.show_cavity = True
        r.resolution_x = r.resolution_y = size
        r.resolution_percentage = 100
        r.image_settings.file_format = "PNG"
        r.film_transparent = False
        r.filepath = path
        bpy.ops.render.render(write_still=True)
    finally:
        (scene.camera, r.engine, r.resolution_x, r.resolution_y, r.resolution_percentage,
         r.filepath, r.image_settings.file_format, r.film_transparent) = saved
        bpy.data.objects.remove(cam)
        bpy.data.cameras.remove(cam_data)
    return {"ok": True, "path": path}


def cmd_export_glb(args):
    path = args["path"]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=bool(args.get("selected_only", False)),
        export_apply=True,
        export_animations=True,
    )
    return {"ok": True, "path": path, "bytes": os.path.getsize(path)}


def cmd_save(args):
    path = args["path"]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=path, copy=bool(args.get("copy", False)))
    return {"ok": True, "path": path}


def cmd_open(args):
    bpy.ops.wm.open_mainfile(filepath=args["path"])
    _namespace.clear()
    return {"ok": True, "path": args["path"]}


COMMANDS = {
    "ping": cmd_ping,
    "exec": cmd_exec,
    "scene_info": cmd_scene_info,
    "reset": cmd_reset,
    "render": cmd_render,
    "export_glb": cmd_export_glb,
    "save": cmd_save,
    "open": cmd_open,
}


def handle(request: dict) -> dict:
    fn = COMMANDS.get(request.get("cmd"))
    if fn is None:
        return {"ok": False, "error": f"unknown command {request.get('cmd')!r}"}
    try:
        reply = fn(request.get("args", {}))
        reply.setdefault("ok", True)
        return reply
    except Exception:
        return {"ok": False, "error": traceback.format_exc()[-8000:]}


# --------------------------------------------------------------------------- socket plumbing

def _read_request(conn):
    data = b""
    while not data.endswith(b"\n"):
        chunk = conn.recv(65536)
        if not chunk:
            break
        data += chunk
    return json.loads(data.decode("utf-8"))


def _send_reply(conn, reply):
    conn.sendall((json.dumps(reply) + "\n").encode("utf-8"))


def _open_listener():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.bind((HOST, PORT))
    s.listen(4)
    return s


def serve_blocking():
    """Headless mode: there is no event loop, so commands run right here on the main thread."""
    s = _open_listener()
    print(f"[tower-bridge] headless Blender listening on {HOST}:{PORT}", flush=True)
    while True:
        conn, _ = s.accept()
        with conn:
            try:
                request = _read_request(conn)
            except Exception:
                continue
            if request.get("cmd") == "quit":
                _send_reply(conn, {"ok": True})
                break
            _send_reply(conn, handle(request))
    s.close()


def _accept_loop(s):
    """Window mode: a thread accepts connections; the main thread runs them from a timer."""
    s.settimeout(0.5)
    while not _stop.is_set():
        try:
            conn, _ = s.accept()
        except socket.timeout:
            continue
        except OSError:
            break
        threading.Thread(target=_serve_conn, args=(conn,), daemon=True).start()
    s.close()


def _serve_conn(conn):
    with conn:
        try:
            request = _read_request(conn)
        except Exception:
            return
        done = threading.Event()
        box = {}
        _jobs.put((request, box, done))
        done.wait(timeout=900)
        _send_reply(conn, box.get("reply", {"ok": False, "error": "Blender did not answer in time"}))


def _drain_jobs():
    while not _jobs.empty():
        request, box, done = _jobs.get()
        box["reply"] = handle(request)
        done.set()
    return 0.05


def register():
    global _listener
    _stop.clear()
    try:
        _listener = _open_listener()
    except OSError as e:
        print(f"[tower-bridge] could not listen on {HOST}:{PORT}: {e}")
        return
    threading.Thread(target=_accept_loop, args=(_listener,), daemon=True).start()
    if not bpy.app.timers.is_registered(_drain_jobs):
        bpy.app.timers.register(_drain_jobs, persistent=True)
    print(f"[tower-bridge] listening on {HOST}:{PORT}")


def unregister():
    _stop.set()
    if bpy.app.timers.is_registered(_drain_jobs):
        bpy.app.timers.unregister(_drain_jobs)


if __name__ == "__main__":
    if bpy.app.background:
        serve_blocking()
    else:
        register()
