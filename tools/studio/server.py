"""Local editor for the design document and the game's upgrades, evolutions and levels."""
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

sys.path[:0] = [str(Path(__file__).resolve().parent), str(Path(__file__).resolve().parents[1])]
from human_runs import default_folder
import rules

SAVE_LOCK = Lock()
IMPORT_LOCK = Lock()

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
DESIGN = ROOT / "DESIGN.md"
PREFERENCES = ROOT / ".studio/preferences.json"
# Picks read from recorded runs. Undo never touches these.
RECORDED = ROOT / ".studio/recorded-picks.json"
CAT = ROOT / "godot/run/catalogue.gd"
EVOLUTIONS = ROOT / "godot/run/evolutions.gd"
CLASSES = ROOT / "godot/run/classes.gd"
LEVELS = ROOT / "godot/run/levels.gd"
STATS = ROOT / "godot/run/stats.gd"
# The catalogue up to version 0.4.0. Old picks refer to it, so never edit it.
LEGACY = json.loads((HERE / "legacy.json").read_text(encoding="utf-8"))
HISTORY = ROOT / "build/studio-history"
TOKEN = secrets.token_urlsafe()
FONTS = ROOT / "godot/art/fonts"
ASSETS = {
    "/": (HERE / "index.html", "text/html; charset=utf-8"),
    "/style.css": (HERE / "style.css", "text/css"),
    "/studio.js": (HERE / "studio.js", "text/javascript; charset=utf-8"),
    "/compare.js": (HERE / "compare.js", "text/javascript; charset=utf-8"),
    "/progress.js": (HERE / "progress.js", "text/javascript; charset=utf-8"),
    "/title.ttf": (FONTS / "BarlowSemiCondensed-ExtraBoldItalic.ttf", "font/ttf"),
    "/label.ttf": (FONTS / "BarlowSemiCondensed-Bold.ttf", "font/ttf"),
}
# Only expose the read-only preview files through Studio.
for asset in (HERE / "fonts").iterdir():
    mime = {".html": "text/html; charset=utf-8", ".webp": "image/webp", ".png": "image/png",
            ".js": "text/javascript; charset=utf-8", ".css": "text/css", ".ttf": "font/ttf",
            ".txt": "text/plain"}.get(asset.suffix)
    if mime and asset.is_file():
        ASSETS["/fonts/" + asset.name] = (asset, mime)
MARKER = "const DATA := "
PARTS_MARKER = "const PARTS := "
CLASSES_MARKER = "const CLASSES := "
KINDS = ["flat", "add", "times", "cut"]
# Minimum, maximum, step. Explicit bounds keep counts and divisors valid.
LIMITS = {
    "hits": [1, 200, 1], "arrows": [1, 16, 1], "bounces": [1, 8, 1], "pierce": [1, 8, 1],
    "stacks": [1, 100, 1], "shots": [1, 100, 1], "charges": [1, 2, 1], "shells": [1, 20, 1],
    "health": [.1, 500, .01], "shield": [1, 500, 1],
    "guard_pct": [0, 95, .01], "chance_pct": [0, 100, .01],
    "cooldown": [.1, 300, .01], "duration": [.1, 120, .01], "delay": [.1, 120, .01],
    "radius": [.1, 80, .01], "range_m": [.1, 250, .01],
    "cadence": [.1, 10, .01], "power": [.1, 20, .01],
    "refund_seconds": [0, 5, .01], "refund_pct": [0, 100, .01], "reload_pct": [0, 100, .01],
    "impulse": [0, 80, .01], "damage": [0, 5000, .01],
    "weight": [0, 500, 1], "default": [0, 500, .01],
    # Evolution paths and class parts.
    "clones": [1, 8, 1], "dashes": [1, 6, 1], "fragments": [1, 12, 1], "pellets": [1, 40, 1],
    "rounds": [1, 50, 1], "blasts": [1, 50, 1], "linked": [1, 30, 1], "spread": [1, 30, 1],
    "slow_pct": [0, 95, .01], "slow_time": [.1, 120, .01],
}
# These count things in a path, though the catalogue uses the same names for amounts.
PATH_LIMITS = {**LIMITS, "limit": [1, 50, 1]}
LEVEL_LIMITS = {
    "max_level": [2, 100, 1], "first_step": [1, 100000, 1], "step_growth": [0, 10000, 1],
    "agent_share": [0, 1, .01], "effect_growth": [0, 1, .001], "owned_pull": [.1, 50, .01],
    "tag_pull": [0, 10, .01], "rarity": [0, 1000, .1], "family": [0, 1000, .1],
}


def require(ok, message="Invalid edit."):
    if not ok:
        raise ValueError(message)


def digest(raw):
    return sha256(raw).hexdigest()


def block(raw, marker=MARKER):
    """The text of a file, the data in one of its blocks, and where the block is."""
    text = raw.decode("utf-8")
    require(text.count(marker) == 1, "Data header missing.")
    start = text.index(marker) + len(marker)
    data, end = json.JSONDecoder().raw_decode(text, start)
    require(isinstance(data, dict), "Invalid data block.")
    return text, data, start, end


def catalogue(raw):
    return block(raw)[1]


def splice(raw, changes, marker=MARKER):
    """Replace records on their own lines, so every other line stays as it was."""
    text, data, start, end = block(raw, marker)
    body = text[start:end]
    for path, value in changes.items():
        *outer, key = path if isinstance(path, tuple) else (path,)
        target = data
        for step in outer:
            target = target[step]
        require(key in target)
        target[key] = value
        line = json.dumps(value, ensure_ascii=False, allow_nan=False)
        body, count = re.subn(r"^(\t{%d}%s: ).*?(,?\r?)$" % (len(outer) + 1, re.escape(json.dumps(key))),
                              lambda m: m[1] + line + m[2], body, flags=re.M)
        require(count == 1, f"{key} is not on one line of its own.")
    require(json.loads(body) == data, "The file layout changed. Edit it by hand.")
    return text[:start] + body + text[end:]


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
                # Recordings without the cards are older than the current catalogue.
                seen = row["cards"][key] if "cards" in row else LEGACY[key]
                level = min(int(row["levels"].get(key, 0)) + 1, seen["levels"])
                # Equality ignores 5 against 5.0, which would change the hash.
                same = next((card for card in (cards.get(key), LEGACY.get(key)) if card == seen), seen)
                offered.append(dict(id=key, name=seen["name"], level=level, revision=revision(same)))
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
        cards, skipped, fresh = catalogue(CAT.read_bytes()), [], False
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


def stat_names():
    found = dict(re.findall(r'^\t"(\w+)": \["([^"]+)", ', STATS.read_text(encoding="utf-8"), re.M))
    require(found, "Could not read the stats in stats.gd.")
    return found


def conditions(cards):
    """Each condition needs code, so only the ones already in use are offered."""
    return sorted({mod[3] for card in cards.values() for mod in card["mods"] if len(mod) > 3})


def workspace():
    require(DESIGN.resolve() == DESIGN and not DESIGN.is_symlink())
    doc = DESIGN.read_bytes()
    raw = CAT.read_bytes()
    cards = catalogue(raw)
    glyphs = (ROOT / "godot/ui/glyphs.gd").read_text(encoding="utf8")
    icons = {k: json.loads(v) for k, v in re.findall(r'^\s*"(\w+)": (\[.*\]),?$', glyphs, re.M)}
    result = dict(design=dict(version=digest(doc), text=doc.decode("utf-8-sig").replace("\r\n", "\n")),
                  cards=cards, version=digest(raw), icons=icons, limits=LIMITS,
                  revisions={key: revision(card) for key, card in cards.items()},
                  legacy={key: dict(card=card, revision=revision(card)) for key, card in LEGACY.items()},
                  stats=stat_names(), kinds=KINDS, conditions=conditions(cards), rarities=rules.RARITIES,
                  families=rules.FAMILIES, weapons=rules.WEAPONS, pathLimits=PATH_LIMITS, levelLimits=LEVEL_LIMITS)
    for name, path in (("evolutions", EVOLUTIONS), ("levels", LEVELS), ("parts", CLASSES)):
        raw = path.read_bytes()
        result[name] = dict(version=digest(raw), data=block(raw, PARTS_MARKER if path == CLASSES else MARKER)[1])
    result["classes"] = block(raw, CLASSES_MARKER)[1]
    try:
        prior, data = preferences()
        result["preferences"] = dict(**data, version=digest(prior or b""))
    except (ValueError, OSError) as exc:
        result["preferenceError"] = str(exc)
    return result


def numeric(key, value, limits=LIMITS):
    low, high, step = limits.get(key, LIMITS["default"])
    require(type(value) in (float, int) and math.isfinite(value) and low <= value <= high
            and math.isclose(round(value / step) * step, value, abs_tol=1e-8),
            f"Check {key}. Range {low} to {high}, step {step}.")


def wording(key, value, old, stats, size, optional=False):
    require(isinstance(value, str) and len(value) <= size and value.isprintable()
            and not set("[]\\").intersection(value), f"Check {key}. Use one line of plain text.")
    require(value.strip() or optional, f"Fill in {key}.")
    tokens = re.findall(r"\{(\w+)\}", value)
    require(all(t in stats for t in tokens) and not re.search(r"[{}]", re.sub(r"\{\w+\}", "", value))
            and (not tokens or key != "name"), "Use only the listed stat names inside braces.")
    require(set(re.findall(r"\{(\w+)\}", old)) <= set(tokens),
            "Keep the original stat placeholders so the card shows its current values.")
    return value


def names(key, value, allowed):
    require(isinstance(value, list) and all(isinstance(v, str) for v in value)
            and len(set(value)) == len(value), f"Check {key}. List each entry once.")
    unknown = [v for v in value if v not in allowed]
    require(not unknown, f"Check {key}. Unknown: {', '.join(unknown)}.")
    return value


def update_card(cards, key, new):
    old = cards[key]
    require(isinstance(new, dict) and new.keys() == old.keys() and new["levels"] == old["levels"])
    card = old.copy()
    numeric("weight", new["weight"])
    require(new["rarity"] in rules.RARITIES and new["family"] in rules.FAMILIES, "Check the rarity and family.")
    card.update(weight=new["weight"], rarity=new["rarity"], family=new["family"])
    stats = new["stats"]
    require(isinstance(stats, dict) and stats.keys() == old["stats"].keys())
    for name, values in stats.items():
        # A short list repeats its last value.
        require(isinstance(values, list) and 1 <= len(values) <= old["levels"], f"Check {name}.")
        for value in values:
            numeric(name, value)
    card["stats"] = {name: stats[name] for name in old["stats"]}
    card["name"] = wording("name", new["name"], old["name"], stats, 36)
    card["text"] = wording("text", new["text"], old["text"], stats, 260)
    card["bonus"] = wording("bonus", new["bonus"], old["bonus"], stats, 150, not old["bonus"])
    require(isinstance(new["tags"], list) and all(
        isinstance(tag, str) and re.fullmatch("[a-z][a-z_]*", tag) for tag in new["tags"]),
        "Check tags. Use lowercase words.")
    card["tags"] = names("tags", new["tags"], new["tags"])
    card["guns"] = names("guns", new["guns"], rules.WEAPONS)
    others = cards.keys() - {key}
    tags = {tag for other in others for tag in cards[other]["tags"]}
    card["needs"] = names("needs", new["needs"], tags | others)
    card["excludes"] = names("excludes", new["excludes"], others)
    require(isinstance(new["mods"], list))
    for mod in new["mods"]:
        require(isinstance(mod, list) and len(mod) in (3, 4) and all(isinstance(part, str) for part in mod)
                and mod[0] in stat_names() and mod[1] in KINDS and mod[2] in stats
                and (len(mod) == 3 or mod[3] in conditions(cards)), "Check the stat changes.")
        require(mod[1] != "cut" or max(stats[mod[2]]) < 100, f"{mod[2]} is a cut, so keep it below 100.")
    card["mods"] = new["mods"]
    return card


def card_changes(cards, key, new):
    """The edited card, and the cards that share a changed exclusion. Both sides list it."""
    card = update_card(cards, key, new)
    changes = {key: card}
    before, after = set(cards[key]["excludes"]), set(card["excludes"])
    for other in before ^ after:
        partner = cards[other]
        rest = [name for name in partner["excludes"] if name != key]
        excludes = partner["excludes"] if key in partner["excludes"] else rest + [key]
        excludes = excludes if other in after else rest
        if excludes != partner["excludes"]:
            changes[other] = {**partner, "excludes": excludes}
    # A tag that another card needs must stay on at least one card.
    after_all = {**cards, **changes}
    tags = {tag for each in after_all.values() for tag in each["tags"]}
    for other, each in after_all.items():
        lost = [need for need in each["needs"] if need not in tags and need not in after_all]
        require(not lost, f"{each['name']} needs {', '.join(lost)}, so keep that tag on a card.")
    return changes


def update_path(old, new):
    require(isinstance(new, dict) and new.keys() == old.keys()
            and (new["slot"], new["owner"]) == (old["slot"], old["owner"])
            and isinstance(new["tiers"], list) and len(new["tiers"]) == len(old["tiers"]))
    tiers = [described(was, now, True) for was, now in zip(old["tiers"], new["tiers"])]
    return {**old, "tiers": tiers}


def described(old, new, renamed=False):
    """A name, a text and one value for each stat. Evolutions and class parts share it."""
    require(isinstance(new, dict) and new.keys() == old.keys() and isinstance(new["stats"], dict)
            and new["stats"].keys() == old["stats"].keys())
    for key, value in new["stats"].items():
        numeric(key, value, PATH_LIMITS)
    # An evolution path finds its class part by name.
    require(renamed or new["name"] == old["name"], "Evolution paths use this name. Change it in the source.")
    result = {**old, "stats": {key: new["stats"][key] for key in old["stats"]}}
    result["name"] = wording("name", new["name"], old["name"], new["stats"], 36)
    result["text"] = wording("text", new["text"], old["text"], new["stats"], 260)
    return result


def level_changes(old, new):
    """The settings that changed, by their place in the data block."""
    require(isinstance(new, dict) and new.keys() == old.keys())
    for key in LEVEL_LIMITS.keys() - {"rarity", "family"}:
        numeric(key, new[key], LEVEL_LIMITS)
    for key in ("rarity", "family"):
        require(isinstance(new[key], dict) and new[key].keys() == old[key].keys())
        for value in new[key].values():
            numeric(key, value, LEVEL_LIMITS)
        require(sum(new[key].values()) > 0, f"At least one {key} needs a weight above 0.")
    top = new["max_level"]

    def rising(values, lowest, strict):
        return (isinstance(values, list) and all(type(v) is int and lowest <= v <= top for v in values)
                and all(a < b or (a == b and not strict) for a, b in zip(values, values[1:])))

    require(rising(new["points_at"], 2, True), f"Evolution points need rising levels from 2 to {top}.")
    require(isinstance(new["plans"], dict) and new["plans"].keys() == old["plans"].keys())
    changes = {key: new[key] for key in old if key != "plans" and new[key] != old[key]}
    for key, plan in old["plans"].items():
        edited = new["plans"][key]
        require(isinstance(edited, dict) and {**edited, "targets": 0} == {**plan, "targets": 0}
                and len(edited["targets"]) == len(plan["targets"]))
        require(rising(edited["targets"], 2, False),
                f"The targets for {key} need levels from 2 to {top} that never fall.")
        if edited["targets"] != plan["targets"]:
            changes[("plans", key)] = {**plan, "targets": edited["targets"]}
    return changes


def build_state(data, cards):
    """A simulated build from the page, checked."""
    weapon, kind, levels, favour = data["weapon"], data["class"], data["build"], data["favour"]
    require(weapon in rules.WEAPONS and kind in block(CLASSES.read_bytes(), CLASSES_MARKER)[1])
    require(favour == "" or favour in rules.RARITIES + rules.FAMILIES)
    require(isinstance(levels, dict) and all(
        key in cards and type(n) is int and 1 <= n <= cards[key]["levels"] for key, n in levels.items()),
        "This build no longer matches the cards. Start a new build.")
    return {"weapon": weapon, "class": kind, "build": levels, "favour": favour}


def make_offer(data):
    raw = CAT.read_bytes()
    levels = LEVELS.read_bytes()
    if data["catalogue"] != digest(raw) or data["levels"] != digest(levels):
        raise FileExistsError("Cards changed on disk. Reload Studio before continuing.")
    cards = catalogue(raw)
    state = build_state(data, cards)
    return dict(offer=rules.offer(cards, block(levels)[1], state["build"], state["weapon"], state["favour"]))


def save_preference(data):
    raw, prefs = preferences()
    if data["version"] != digest(raw or b""):
        raise FileExistsError("Picks changed in another tab. Reload Studio before continuing.")
    catalog = CAT.read_bytes()
    if data["catalogue"] != digest(catalog):
        raise FileExistsError("Cards changed on disk. Reload Studio before continuing.")
    cards = catalogue(catalog)
    now = datetime.now(timezone.utc).isoformat()
    if data["kind"] == "pick":
        ids, levels = data["ids"], data["levels"]
        automatic = data["source"] == "automatic"
        state = build_state(data, cards)
        # A build that is nearly full can be offered fewer than three.
        require(isinstance(ids, list) and len(ids) == len(set(ids)) and data["picked"] in ids
                and (1 if automatic else 3) <= len(ids) <= 3, "Choose three different cards.")
        require(isinstance(levels, list) and len(levels) == len(ids))
        offered = []
        for key, level in zip(ids, levels):
            card = cards[key]
            require(type(level) is int and 1 <= level <= card["levels"])
            require(not automatic or (level == state["build"].get(key, 0) + 1 and rules.eligible(
                cards, state["build"], state["weapon"], key)), f"This build cannot be offered {card['name']}.")
            offered.append(dict(id=key, name=card["name"], level=level, revision=revision(card)))
        require(data["source"] in ("automatic", "manual"))
        entry = dict(time=now, offered=offered, picked=data["picked"], source=data["source"], **state)
        prefs["picks"].append(entry)
    elif data["kind"] == "undo":
        require(prefs["picks"], "There are no picks to undo.")
        # Only picks from the current offer rules carry a build.
        require("build" in prefs["picks"][-1], "The last pick is from an earlier version. Studio keeps those.")
        entry = prefs["picks"].pop()
    else:
        key, action = data["id"], data["decision"]
        require(key in cards and action in ("Keep", "Rework", "Remove", ""))
        entry = dict(time=now, decision=action, revision=revision(cards[key]))
        before = prefs["reviews"].get(key)
        if before and before["revision"] != entry["revision"]:
            prefs.setdefault("pastReviews", []).append(dict(id=key, **before))
        if action:
            prefs["reviews"][key] = entry
        else:
            prefs["reviews"].pop(key, None)
    output = (json.dumps(prefs, ensure_ascii=False, indent=2) + "\n").encode()
    PREFERENCES.parent.mkdir(exist_ok=True)
    replace_file(PREFERENCES, raw, output)
    return dict(version=digest(output), entry=entry, pastReviews=prefs.get("pastReviews", []))


def save(data):
    if data["kind"] in ("pick", "undo", "review"):
        return save_preference(data)
    changes = {}
    if data["kind"] == "doc":
        path = DESIGN
        raw = path.read_bytes()
        content = data["text"]
        require(isinstance(content, str) and content.strip() and "\0" not in content, "The document is empty.")
        content = content.replace("\r\n", "\n")
        if raw.startswith(b"\xef\xbb\xbf"):
            content = "\ufeff" + content
        if b"\r\n" in raw:
            content = content.replace("\n", "\r\n")
    else:
        path = {"card": CAT, "evolution": EVOLUTIONS, "part": CLASSES, "levels": LEVELS}.get(data["kind"])
        require(path)
        raw = path.read_bytes()
        marker = PARTS_MARKER if data["kind"] == "part" else MARKER
        records = block(raw, marker)[1]
        if data["kind"] == "levels":
            changes = level_changes(records, data["record"])
        else:
            key = data["id"]
            require(key in records)
            if data["kind"] == "card":
                changes = card_changes(records, key, data["record"])
            else:
                edit = update_path if data["kind"] == "evolution" else described
                changes = {key: edit(records[key], data["record"])}
        content = splice(raw, changes, marker)
    require(path.resolve() == path and not path.is_symlink())
    if data["version"] != digest(raw):
        raise FileExistsError("The file changed on disk. Copy your edits before reloading the page.")
    output = content.encode("utf8")
    require(HISTORY.resolve() == HISTORY)
    HISTORY.mkdir(parents=True, exist_ok=True)
    backup = HISTORY / (datetime.now().strftime("%Y%m%d-%H%M%S-%f-") + path.name)
    with backup.open("xb") as f:
        f.write(raw)
    replace_file(path, raw, output)
    result = {"version": digest(output)}
    if data["kind"] == "card":
        result["cards"] = changes
        result["revisions"] = {name: revision(card) for name, card in changes.items()}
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
        if not self.allowed() or self.path not in ("/save", "/offer") or self.headers.get("X-Studio") != TOKEN:
            return self.reply(403, {"error": "Reload Studio to reconnect."})
        try:
            size = int(self.headers.get("Content-Length", "0"))
            require(0 < size <= 2_000_000, "The edit exceeds 2 MB.")
            data = json.loads(self.rfile.read(size))
            require(isinstance(data, dict))
            with SAVE_LOCK:
                result = save(data) if self.path == "/save" else make_offer(data)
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
