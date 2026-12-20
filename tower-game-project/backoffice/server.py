"""Tower Game backoffice: register items, generate concepts and 3D models, publish them to the game.

    python backoffice/server.py            then open http://127.0.0.1:8765
    (or double-click backoffice/start.cmd)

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
ROOTS = {"game": store.PROJECT / "assets", "media": store.MEDIA}
MAX_UPLOAD = 8 * 1024 * 1024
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
                return self._file(STATIC / "index.html")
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
            if len(api) == 2 and api[0] == "items":
                it = store.get(api[1])
                if not it:
                    return self._error(404, "no such item")
                return self._json({**it, "problems": store.problems(it), "game_entry": store.game_entry(it)})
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
            if api == ["items"]:
                return self._json(store.create(self._data()), 201)
            if len(api) == 3 and api[0] == "items":
                item_id, action = api[1], api[2]
                if not store.get(item_id):
                    return self._error(404, "no such item")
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
                if action in ("concept", "model", "preview"):
                    if action != "preview" and any(j["status"] in ("queued", "running") and j["kind"] == action
                                                   for j in store.jobs(item_id)):
                        return self._error(409, f"a {action} job is already waiting for this item")
                    notes = self._data().get("notes", "")
                    return self._json({"job": jobs.submit(item_id, action, notes)}, 202)
                if action == "publish":
                    return self._json(store.publish(item_id))
                if action == "unpublish":
                    return self._json(store.unpublish(item_id))
            if api == ["game-data", "monsters"]:
                return self._json(write_monsters(self._data()))
            if api == ["jobs", "smoke"]:
                return self._json({"job": jobs.submit(None, "smoke")}, 202)
            if len(api) == 3 and api[0] == "jobs" and api[2] == "cancel":
                return self._json({"ok": jobs.cancel(int(api[1]))})
            return self._error(404, "no such endpoint")
        except (ValueError, KeyError) as e:
            return self._error(400, str(e).strip("'"))
        except Exception as e:  # noqa: BLE001
            return self._error(500, str(e))

    def do_PUT(self):
        if not self._local_only():
            return
        parts = [p for p in urlparse(self.path).path.split("/") if p]
        try:
            if len(parts) == 3 and parts[:2] == ["api", "items"]:
                return self._json(store.update(parts[2], self._data()))
            return self._error(404, "no such endpoint")
        except KeyError:
            return self._error(404, "no such item")
        except ValueError as e:
            return self._error(400, str(e))

    def do_DELETE(self):
        if not self._local_only():
            return
        parts = [p for p in urlparse(self.path).path.split("/") if p]
        try:
            if len(parts) == 3 and parts[:2] == ["api", "items"]:
                store.delete(parts[2])
                return self._json({"ok": True})
            return self._error(404, "no such endpoint")
        except ValueError as e:
            return self._error(400, str(e))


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
    print(f"Tower backoffice on {url}  (Ctrl+C to stop)")
    print("tools found:", ", ".join(k for k, v in jobs.tools().items() if v) or "none")
    if args.open:
        webbrowser.open(url)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
