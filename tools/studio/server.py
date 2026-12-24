"""Local editor for the design notebook and the game's upgrade catalogue."""
from datetime import datetime
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import NamedTemporaryFile
import json
import math
import re
import secrets
from threading import Lock
import webbrowser

SAVE_LOCK = Lock()

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
DESIGN = ROOT / "design"
CAT = ROOT / "godot/run/catalogue.gd"
HISTORY = ROOT / "build/studio-history"
TOKEN = secrets.token_urlsafe()
FONTS = ROOT / "godot/art/fonts"
ASSETS = {
    "/": (HERE / "index.html", "text/html; charset=utf-8"),
    "/style.css": (HERE / "style.css", "text/css"),
    "/studio.js": (HERE / "studio.js", "text/javascript; charset=utf-8"),
    "/title.ttf": (FONTS / "BarlowSemiCondensed-ExtraBoldItalic.ttf", "font/ttf"),
    "/label.ttf": (FONTS / "BarlowSemiCondensed-Bold.ttf", "font/ttf"),
}
MARKER = "const DATA := "
# Minimum, maximum, step. Explicit bounds keep counts and divisors valid.
LIMITS = {
    "hits": [1, 200, 1], "interval": [1, 200, 1], "darts": [1, 16, 1],
    "extra_dashes": [1, 6, 1], "fragments": [1, 8, 1], "bounces": [1, 8, 1],
    "health": [1, 500, 1], "shells": [1, 20, 1], "shield": [1, 500, 1],
    "guard_pct": [0, 95, .01], "threshold_pct": [1, 99, .01],
    "cooldown": [.1, 300, .01], "duration": [.1, 120, .01],
    "radius": [.1, 80, .01], "range_m": [.1, 250, .01],
    "cadence": [.1, 10, .01], "power": [.1, 20, .01],
    "refund_seconds": [0, 2, .01], "drag_pct": [1, 100, .01],
    "hover_pct": [0, 100, .01], "reload_pct": [0, 100, .01],
    "impulse": [0, 80, .01], "damage": [0, 5000, .01],
    "weight": [0, 500, 1], "default": [0, 500, .01],
}


def require(ok, message="Invalid edit."):
    if not ok:
        raise ValueError(message)


def document(name):
    require(isinstance(name, str) and name.endswith(".md") and
            not set('/\\:\0').intersection(name) and not name.startswith(".") and
            not re.fullmatch(r"(?i)(?:con|prn|aux|nul|com\d|lpt\d)(?:\..*)?", name),
            "Choose another document name.")
    path = DESIGN / name
    require(path.resolve().parent == DESIGN and not path.is_symlink())
    return path


def digest(raw):
    return sha256(raw).hexdigest()


def catalogue(raw):
    head, sep, data = raw.decode("utf-8").partition(MARKER)
    require(sep, "Catalogue header missing.")
    return head + sep, json.loads(data)


def workspace():
    docs = {}
    for path in sorted(DESIGN.glob("*.md")):
        if path.is_file() and not path.is_symlink() and not path.name.startswith("."):
            raw = document(path.name).read_bytes()
            docs[path.name] = dict(version=digest(raw), text=raw.decode("utf-8-sig").replace("\r\n", "\n"))
    raw = CAT.read_bytes()
    glyphs = (ROOT / "godot/ui/glyphs.gd").read_text(encoding="utf8")
    icons = {k: json.loads(v) for k, v in re.findall(r'^\s*"(\w+)": (\[.*\]),?$', glyphs, re.M)}
    return dict(docs=docs, cards=catalogue(raw)[1], version=digest(raw), icons=icons, limits=LIMITS)


def numeric(key, value):
    low, high, step = LIMITS.get(key, LIMITS["default"])
    require(type(value) in (float, int) and math.isfinite(value) and low <= value <= high
            and math.isclose(round(value / step) * step, value, abs_tol=1e-8),
            f"Check {key}. Range {low} to {high}, step {step}.")


def update_card(old, new):
    require(isinstance(new, dict) and new.keys() == old.keys())
    card = old.copy()
    if "weight" in old:
        numeric("weight", new["weight"])
        require(new["rarity"] in ("Common", "Rare", "Legendary"))
        card.update(weight=new["weight"], rarity=new["rarity"])
    stats = new["stats"]
    require(isinstance(stats, dict) and stats.keys() == old["stats"].keys())
    for key, values in stats.items():
        width = len(old["stats"][key])
        require(isinstance(values, list) and (len(values) == width or
                (width == 2 and len(values) == old["levels"] == 3)))
        for value in values:
            numeric(key, value)
    card["stats"] = {key: stats[key] for key in old["stats"]}
    for key, size in (("name", 36), ("text", 260), ("bonus", 150)):
        value = new[key]
        require(isinstance(value, str) and len(value) <= size and value.isprintable()
                and not set("[]\\").intersection(value), f"Check {key}. Use one line of plain text.")
        require(value.strip() or (key == "bonus" and not old["bonus"]), f"Fill in {key}.")
        tokens = re.findall(r"\{(\w+)\}", value)
        require(all(t in stats for t in tokens) and not re.search(r"[{}]", re.sub(r"\{\w+\}", "", value))
                and (not tokens or key != "name"), "Use only the listed stat names inside braces.")
        require(set(re.findall(r"\{(\w+)\}", old[key])) <= set(tokens),
                "Keep the original stat placeholders so the card shows its current values.")
        card[key] = value
    return card


def save(data):
    require(isinstance(data, dict))
    if data["kind"] == "card":
        path = CAT
        raw = path.read_bytes()
        header, cards = catalogue(raw)
        key = data["id"]
        require(key in cards)
        cards[key] = update_card(cards[key], data["card"])
        # Keep one record per line so unrelated cards have clean diffs.
        rows = ['\t' + json.dumps(k) + ': ' + json.dumps(v, ensure_ascii=False, allow_nan=False)
                for k, v in cards.items()]
        content = header.replace("\r\n", "\n") + "{\n" + ",\n".join(rows) + "\n}\n"
    else:
        require(data["kind"] == "doc")
        path = document(data["id"])
        raw = path.read_bytes() if path.exists() else None
        if raw is None:
            require(re.fullmatch(r"[a-z0-9][a-z0-9-]{0,79}\.md", path.name), "Use a short file name.")
        content = data["text"]
        require(isinstance(content, str) and content.strip() and "\0" not in content, "The document is empty.")
        content = content.replace("\r\n", "\n")
        if raw and raw.startswith(b"\xef\xbb\xbf"):
            content = "\ufeff" + content
    require(path.resolve() == path and not path.is_symlink())
    if data["version"] != (digest(raw) if raw is not None else None):
        raise FileExistsError("The file changed on disk. Copy your edits before reloading the page.")
    if raw and b"\r\n" in raw:
        content = content.replace("\n", "\r\n")
    output = content.encode("utf8")
    if raw is not None:
        require(HISTORY.resolve() == HISTORY)
        HISTORY.mkdir(parents=True, exist_ok=True)
        backup = HISTORY / (datetime.now().strftime("%Y%m%d-%H%M%S-%f-") + path.name)
        with backup.open("xb") as f:
            f.write(raw)
    with NamedTemporaryFile(dir=path.parent, delete=False, suffix=".tmp") as tmp:
        temp = Path(tmp.name)
        tmp.write(output)
    try:
        if raw is None:
            # Do not replace an existing document on a concurrent create.
            path.hardlink_to(temp)
        else:
            if path.read_bytes() != raw:
                raise FileExistsError("The file changed. Reload before saving.")
            temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)
    return {"version": digest(output)}


class Handler(BaseHTTPRequestHandler):
    def reply(self, code, content, mime="application/json"):
        raw = content if isinstance(content, bytes) else json.dumps(content).encode()
        self.send_response(code)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(raw)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Content-Security-Policy", "default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'")
        self.end_headers()
        self.wfile.write(raw)

    def allowed(self):
        return self.headers.get("Host") == f"127.0.0.1:{self.server.server_port}"

    def do_GET(self):
        if not self.allowed():
            return self.reply(403, {})
        try:
            if self.path == "/api":
                return self.reply(200, dict(token=TOKEN, **workspace()))
            if self.path in ASSETS:
                path, mime = ASSETS[self.path]
                return self.reply(200, path.read_bytes(), mime)
            self.reply(404, {})
        except (OSError, ValueError) as exc:
            self.reply(500, {"error": str(exc)})

    def do_POST(self):
        if not self.allowed() or self.path != "/save" or self.headers.get("X-Studio") != TOKEN:
            return self.reply(403, {"error": "Reload Studio to reconnect."})
        try:
            size = int(self.headers.get("Content-Length", "0"))
            require(0 < size <= 2_000_000, "The edit exceeds 2 MB.")
            data = json.loads(self.rfile.read(size))
            with SAVE_LOCK:
                result = save(data)
            self.reply(200, result)
        except FileExistsError as exc:
            self.reply(409, {"error": str(exc)})
        except (KeyError, TypeError, ValueError, OverflowError, OSError) as exc:
            self.reply(400, {"error": str(exc)})


if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        url = f"http://127.0.0.1:{server.server_port}/"
        print(f"Vagrant Studio   {url}\nClose this window to stop Studio.")
        webbrowser.open(url)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            pass
