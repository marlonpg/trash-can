"""The Tower Studio's local helper: the AI art jobs (concept, 3D model, previews), the smoke test,
the game's 3D files for the studio's viewers, and writing the data files of the next build.

    python backoffice/server.py            (or double-click backoffice/start.cmd)
    then open the studio: http://localhost:7780/admin/

Standard library only (no install). Local only: it listens on 127.0.0.1.
"""

import argparse
import atexit
import json
import mimetypes
import sys
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, unquote, urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import jobs  # noqa: E402
import store  # noqa: E402

STATIC = store.HERE / "static"
# read-only file roots the UI may load (3D models, icons, media)
ROOTS = {"game": store.PROJECT / "assets", "media": store.MEDIA, "versions": store.DATA / "versions"}
MAX_UPLOAD = 8 * 1024 * 1024
STUDIO = "http://localhost:7780/admin/#items"
mimetypes.add_type("model/gltf-binary", ".glb")
mimetypes.add_type("text/javascript", ".js")


class Handler(BaseHTTPRequestHandler):
    server_version = "TowerBackoffice/1"

    def log_message(self, fmt, *args):  # quiet: only errors
        if args and str(args[1]).startswith(("4", "5")):
            sys.stderr.write("%s %s\n" % (self.command, fmt % args))

    # ---------------------------------------------------------------- helpers
    def _send(self, code: int, body: bytes, ctype: str, extra: dict | None = None) -> None:
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        origin = self.headers.get("Origin")
        if origin and urlparse(origin).hostname in ("127.0.0.1", "localhost"):
            # the Tower Studio (the game server's admin page, another local port) loads models and exports data here
            self.send_header("Access-Control-Allow-Origin", origin)
            self.send_header("Vary", "Origin")
        for k, v in (extra or {}).items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def _json(self, data, code: int = 200) -> None:
        self._send(code, json.dumps(data, ensure_ascii=False).encode("utf-8"), "application/json; charset=utf-8")

    def _error(self, code: int, msg: str) -> None:
        self._json({"error": msg}, code)

    def _body(self) -> bytes:
        n = int(self.headers.get("Content-Length") or 0)
        if n > MAX_UPLOAD:
            raise ValueError("too large")
        return self.rfile.read(n) if n else b""

    def _data(self) -> dict:
        raw = self._body()
        return json.loads(raw.decode("utf-8")) if raw else {}

    def _file(self, path: Path) -> None:
        if not path.is_file():
            return self._error(404, "not found")
        ctype = mimetypes.guess_type(path.name)[0] or "application/octet-stream"
        self._send(200, path.read_bytes(), ctype)

    def _safe(self, root: Path, rel: str) -> Path | None:
        p = (root / unquote(rel)).resolve()
        return p if p.is_relative_to(root.resolve()) else None

    def _local_only(self) -> bool:
        # refuse requests made by other web pages (the API changes files)
        origin = self.headers.get("Origin")
        host = self.headers.get("Host", "")
        ok = host.split(":")[0] in ("127.0.0.1", "localhost") and (
            origin is None or urlparse(origin).hostname in ("127.0.0.1", "localhost"))
        if not ok:
            self._error(403, "local use only")
        return ok

    # ---------------------------------------------------------------- routes
    def do_GET(self):
        if not self._local_only():
            return
        url = urlparse(self.path)
        parts = [p for p in url.path.split("/") if p]
        q = parse_qs(url.query)
        try:
            if not parts:
                return self._file(STATIC / "index.html")  # a pointer to the studio
            if parts[0] == "static":
                p = self._safe(STATIC, "/".join(parts[1:]))
                return self._file(p) if p else self._error(404, "not found")
            if parts[0] in ROOTS:
                p = self._safe(ROOTS[parts[0]], "/".join(parts[1:]))
                return self._file(p) if p else self._error(404, "not found")
            if parts[0] != "api":
                return self._error(404, "not found")
            api = parts[1:]
            if api == ["meta"]:
                return self._json({**store.game_meta(), "tools": jobs.tools()})
            if api == ["items"]:
                return self._json(store.list_items())
            if len(api) == 2 and api[0] == "art":
                # the studio's Items tab: which art files an item has, and its jobs
                model = q.get("model", [api[1]])[0]
                if not store.ID_RE.match(api[1]) or not store.ID_RE.match(model):
                    return self._error(400, "bad id")
                js = store.jobs(api[1], 40)
                for j in js:
                    if j["status"] == "running":
                        j.update(jobs.step_of(j["id"]))
                return self._json({"files": store.files_of({"id": api[1], "model": model}), "tools": jobs.tools(),
                                   "jobs": js, **jobs.versions_of(api[1])})
            if api == ["jobs"]:
                return self._json(store.jobs(q.get("item", [None])[0]))
            if len(api) == 3 and api[0] == "jobs" and api[2] == "log":
                p = jobs.log_path(int(api[1]))
                text = p.read_text(encoding="utf-8", errors="replace") if p.exists() else ""
                return self._json({"job": store.job_get(int(api[1])), "log": text[-60000:]})
            return self._error(404, "no such endpoint")
        except Exception as e:  # noqa: BLE001
            return self._error(500, str(e))

    def do_POST(self):
        if not self._local_only():
            return
        parts = [p for p in urlparse(self.path).path.split("/") if p]
        try:
            if parts[:1] != ["api"]:
                return self._error(404, "not found")
            api = parts[1:]
            if len(api) == 3 and api[0] == "items":
                item_id, action = api[1], api[2]
                data = {} if action == "concept-upload" else self._data()
                if isinstance(data.get("item"), dict):  # the studio sends the item with each job
                    store.upsert(item_id, data["item"])
                if not store.get(item_id):
                    return self._error(404, "no such item")
                if action == "sync":
                    return self._json(store.get(item_id))
                if action == "concept-upload":
                    data = self._body()
                    if not data.startswith(b"\x89PNG"):
                        return self._error(400, "upload a PNG image")
                    out = store.MEDIA / item_id
                    out.mkdir(parents=True, exist_ok=True)
                    (out / "concept.png").write_bytes(data)
                    it = store.get(item_id)
                    if it["status"] == "idea":
                        store.update(item_id, {"status": "concept"})
                    return self._json(store.get(item_id))
                if action == "restore":
                    return self._json(jobs.restore(item_id, int(data.get("version", 0))))
                if action in ("concept", "model", "refine", "preview"):
                    same = ("model", "refine") if action in ("model", "refine") else (action,)
                    if action != "preview" and any(j["status"] in ("queued", "running") and j["kind"] in same
                                                   for j in store.jobs(item_id)):
                        return self._error(409, "the AI is still working on this item: wait for it (or cancel it)")
                    notes = str(data.get("notes", ""))
                    return self._json({"job": jobs.submit(item_id, action, notes)}, 202)
            if api == ["game-data", "monsters"]:
                return self._json(write_monsters(self._data()))
            if api == ["game-data", "loot"]:
                return self._json(write_loot(self._data()))
            if api == ["game-data", "items"]:
                return self._json(store.write_export(self._data()))
            if api == ["jobs", "smoke"]:
                return self._json({"job": jobs.submit(None, "smoke")}, 202)
            if len(api) == 3 and api[0] == "jobs" and api[2] == "cancel":
                return self._json({"ok": jobs.cancel(int(api[1]))})
            return self._error(404, "no such endpoint")
        except (ValueError, KeyError) as e:
            return self._error(400, str(e).strip("'"))
        except Exception as e:  # noqa: BLE001
            return self._error(500, str(e))


def write_monsters(data: dict) -> dict:
    """The Tower Studio's "Export for the build": every monster into data/monsters.json (what the game
    loads) and the server's copy (they must stay equal; CharacterTest checks it)."""
    monsters = data.get("monsters")
    if not isinstance(monsters, list) or not monsters:
        raise ValueError("no monsters in it")
    ids = set()
    for m in monsters:
        if not isinstance(m, dict) or not isinstance(m.get("id"), str) or not m.get("name"):
            raise ValueError("every monster needs an id and a name")
        if m["id"] in ids:
            raise ValueError("twice the same id: " + m["id"])
        ids.add(m["id"])
    text = json.dumps({"monsters": monsters}, indent="\t", ensure_ascii=False) + "\n"
    written = []
    for rel in ("data/monsters.json", "server/src/main/resources/monsters.json"):
        (store.PROJECT / rel).write_text(text, encoding="utf-8", newline="\n")
        written.append(rel)
    return {"ok": True, "count": len(monsters), "written": written}


def write_loot(data: dict) -> dict:
    """The Tower Studio's Loot tab, "Export for the build": the loot rules into data/loot.json and the server's
    copy (they must stay equal; LootTest checks it). The server checked them before (Loot.check)."""
    need = ("rarity", "gold", "tables", "champion", "jewels", "precious_jewels", "upgrades")
    if not isinstance(data, dict) or any(k not in data for k in need):
        raise ValueError("not loot rules: needs " + ", ".join(need))
    text = json.dumps(data, indent="\t", ensure_ascii=False) + "\n"
    written = []
    for rel in ("data/loot.json", "server/src/main/resources/loot.json"):
        (store.PROJECT / rel).write_text(text, encoding="utf-8", newline="\n")
        written.append(rel)
    return {"ok": True, "written": written}


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--open", action="store_true", help="open the browser")
    args = ap.parse_args()
    store.init()
    jobs.start_worker()
    atexit.register(jobs.stop_blender)
    httpd = ThreadingHTTPServer(("127.0.0.1", args.port), Handler)
    url = f"http://127.0.0.1:{args.port}"
    print(f"Tower Studio helper on {url}  (Ctrl+C to stop). The studio: {STUDIO}")
    print("tools found:", ", ".join(k for k, v in jobs.tools().items() if v) or "none")
    if args.open:
        webbrowser.open(STUDIO)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
