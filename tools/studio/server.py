"""Local editor for the design document and the game's upgrade catalogue."""
from datetime import datetime, timezone
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import NamedTemporaryFile
import json
import math
import re
import secrets
import sys
from threading import Lock
import webbrowser

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from human_runs import default_folder

SAVE_LOCK = Lock()
IMPORT_LOCK = Lock()

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
DESIGN = ROOT / "DESIGN.md"
PREFERENCES = ROOT / ".studio/preferences.json"
# Picks read from recorded runs. Undo never touches these.
RECORDED = ROOT / ".studio/recorded-picks.json"
CAT = ROOT / "godot/run/catalogue.gd"
HISTORY = ROOT / "build/studio-history"
TOKEN = secrets.token_urlsafe()
FONTS = ROOT / "godot/art/fonts"
ASSETS = {
    "/": (HERE / "index.html", "text/html; charset=utf-8"),
    "/style.css": (HERE / "style.css", "text/css"),
    "/studio.js": (HERE / "studio.js", "text/javascript; charset=utf-8"),
    "/compare.js": (HERE / "compare.js", "text/javascript; charset=utf-8"),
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


def digest(raw):
    return sha256(raw).hexdigest()


def catalogue(raw):
    head, sep, data = raw.decode("utf-8").partition(MARKER)
    require(sep, "Catalogue header missing.")
    return head + sep, json.loads(data)


def revision(card):
    return digest(json.dumps(card, sort_keys=True).encode())


def preferences():
    require(PREFERENCES.resolve() == PREFERENCES and not PREFERENCES.is_symlink())
    raw = PREFERENCES.read_bytes() if PREFERENCES.exists() else None
    data = json.loads(raw) if raw is not None else {"picks": [], "reviews": {}}
    require(isinstance(data, dict) and isinstance(data.get("picks"), list)
            and isinstance(data.get("reviews"), dict), "Invalid preference file.")
    return raw, data


def read_picks(path, cards):
    """The upgrade choices in one finished recording. Contracts are not cards."""
    picks = []
    with path.open("rb") as stream:
        start = json.loads(stream.readline())
        require((start["type"], start["source"], start["format"]) == ("start", "human_solo", 1),
                "Unsupported recording.")
        for line in stream:
            # Frames are nearly all of the file. Skip them without parsing.
            if not line.startswith(b'{"type":"choice"'):
                continue
            row = json.loads(line)
            if row["kind"] != "upgrade":
                continue
            offered = []
            for key in row["options"]:
                now = cards.get(key)
                # Older recordings lack the cards, so assume today's on first import.
                seen = row.get("cards", {}).get(key, now)
                if seen is None:
                    continue
                level = min(int(row["levels"].get(key, 0)) + 1, seen["levels"])
                # Equality ignores 5 against 5.0, which would change the hash.
                offered.append(dict(id=key, name=seen["name"], level=level,
                                    revision=revision(now if seen == now else seen)))
            picks.append(dict(run=start["id"], time=start["utc"], space=row["space"], offered=offered,
                              picked=row["options"][row["selected"]], source="recorded"))
    return picks


def recorded():
    """Import new recordings once. Later card edits must not change what was seen."""
    with IMPORT_LOCK:
        require(RECORDED.resolve() == RECORDED and not RECORDED.is_symlink())
        raw = RECORDED.read_bytes() if RECORDED.exists() else None
        runs = json.loads(raw) if raw is not None else {}
        require(isinstance(runs, dict), "Invalid recorded picks file.")
        cards, skipped, fresh = catalogue(CAT.read_bytes())[1], [], False
        for path in sorted(default_folder().glob("*.jsonl")):
            if path.name in runs:
                continue
            try:
                runs[path.name] = read_picks(path, cards)
                fresh = True
            except (OSError, ValueError, KeyError, IndexError, TypeError, AttributeError):
                skipped.append(path.name)
        if fresh:
            RECORDED.parent.mkdir(exist_ok=True)
            replace_file(RECORDED, raw, (json.dumps(runs, ensure_ascii=False, indent=1) + "\n").encode())
        return dict(runs=len(runs), picks=[pick for name in sorted(runs) for pick in runs[name]], skipped=skipped)


def workspace():
    require(DESIGN.resolve() == DESIGN and not DESIGN.is_symlink())
    doc = DESIGN.read_bytes()
    raw = CAT.read_bytes()
    cards = catalogue(raw)[1]
    glyphs = (ROOT / "godot/ui/glyphs.gd").read_text(encoding="utf8")
    icons = {k: json.loads(v) for k, v in re.findall(r'^\s*"(\w+)": (\[.*\]),?$', glyphs, re.M)}
    result = dict(design=dict(version=digest(doc), text=doc.decode("utf-8-sig").replace("\r\n", "\n")),
                  cards=cards, version=digest(raw), icons=icons, limits=LIMITS,
                  revisions={key: revision(card) for key, card in cards.items()})
    try:
        prior, data = preferences()
        result["preferences"] = dict(**data, version=digest(prior or b""))
    except (ValueError, OSError) as exc:
        result["preferenceError"] = str(exc)
    return result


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


def save_preference(data):
    raw, prefs = preferences()
    if data["version"] != digest(raw or b""):
        raise FileExistsError("Picks changed in another tab. Reload Studio before continuing.")
    catalog = CAT.read_bytes()
    if data["catalogue"] != digest(catalog):
        raise FileExistsError("Cards changed on disk. Reload Studio before continuing.")
    cards = catalogue(catalog)[1]
    now = datetime.now(timezone.utc).isoformat()
    if data["kind"] == "pick":
        ids, levels = data["ids"], data["levels"]
        require(isinstance(ids, list) and len(ids) == len(set(ids)) == 3 and data["picked"] in ids,
                "Choose three different cards.")
        require(isinstance(levels, list) and len(levels) == 3)
        offered = []
        for key, level in zip(ids, levels):
            card = cards[key]
            require(type(level) is int and 1 <= level <= card["levels"])
            offered.append(dict(id=key, name=card["name"], level=level, revision=revision(card)))
        require(data["source"] in ("automatic", "manual"))
        entry = dict(time=now, offered=offered, picked=data["picked"], source=data["source"])
        prefs["picks"].append(entry)
    elif data["kind"] == "undo":
        require(prefs["picks"], "There are no picks to undo.")
        entry = prefs["picks"].pop()
    else:
        key, action = data["id"], data["decision"]
        require(key in cards and action in ("Keep", "Rework", "Remove", ""))
        entry = dict(time=now, decision=action, revision=revision(cards[key]))
        if action:
            prefs["reviews"][key] = entry
        else:
            prefs["reviews"].pop(key, None)
    output = (json.dumps(prefs, ensure_ascii=False, indent=2) + "\n").encode()
    PREFERENCES.parent.mkdir(exist_ok=True)
    replace_file(PREFERENCES, raw, output)
    return dict(version=digest(output), entry=entry)


def save(data):
    require(isinstance(data, dict))
    if data["kind"] in ("pick", "undo", "review"):
        return save_preference(data)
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
        path = DESIGN
        raw = path.read_bytes()
        content = data["text"]
        require(isinstance(content, str) and content.strip() and "\0" not in content, "The document is empty.")
        content = content.replace("\r\n", "\n")
        if raw and raw.startswith(b"\xef\xbb\xbf"):
            content = "\ufeff" + content
    require(path.resolve() == path and not path.is_symlink())
    if data["version"] != digest(raw):
        raise FileExistsError("The file changed on disk. Copy your edits before reloading the page.")
    if raw and b"\r\n" in raw:
        content = content.replace("\n", "\r\n")
    output = content.encode("utf8")
    require(HISTORY.resolve() == HISTORY)
    HISTORY.mkdir(parents=True, exist_ok=True)
    backup = HISTORY / (datetime.now().strftime("%Y%m%d-%H%M%S-%f-") + path.name)
    with backup.open("xb") as f:
        f.write(raw)
    replace_file(path, raw, output)
    result = {"version": digest(output)}
    if data["kind"] == "card":
        result["revision"] = revision(cards[key])
    return result


def replace_file(path, raw, output):
    with NamedTemporaryFile(dir=path.parent, delete=False, suffix=".tmp") as tmp:
        temp = Path(tmp.name)
        tmp.write(output)
    try:
        if raw is None:
            # Another Studio process may have saved the first pick.
            path.hardlink_to(temp)
        else:
            if path.read_bytes() != raw:
                raise FileExistsError("The file changed. Reload before saving.")
            temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)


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
            if self.path == "/recorded":
                return self.reply(200, recorded())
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
