"""Test Studio against a temporary copy of the game data. It never touches the real files."""
from collections import Counter
from pathlib import Path
import http.client
import importlib
import json
import os
import shutil
import sys
import tempfile
import threading
import unittest

REPO = Path(__file__).resolve().parents[2]
FILES = ["DESIGN.md", "tools/human_runs.py", "godot/ui/glyphs.gd"] + [
    f"godot/run/{name}.gd" for name in ("catalogue", "evolutions", "classes", "levels", "stats")]
DATA = [name for name in FILES if name.startswith("godot/run/")]


class StudioTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory(dir=os.environ.get("STUDIO_TEST_DIR"))
        cls.root = Path(cls.folder.name).resolve() / "Vagrant"
        for name in FILES:
            (cls.root / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(REPO / name, cls.root / name)
        shutil.copytree(REPO / "tools/studio", cls.root / "tools/studio", ignore=shutil.ignore_patterns("__pycache__"))
        sys.dont_write_bytecode = True
        sys.path.insert(0, str(cls.root / "tools/studio"))
        for name in ("server", "rules", "human_runs"):
            sys.modules.pop(name, None)
        cls.studio = importlib.import_module("server")
        assert cls.studio.ROOT == cls.root, "Studio must run on the copy."
        cls.runs = cls.root / "runs"
        cls.runs.mkdir()
        cls.studio.default_folder = lambda: cls.runs
        cls.studio.Handler.log_message = lambda *args: None
        cls.server = cls.studio.ThreadingHTTPServer(("127.0.0.1", 0), cls.studio.Handler)
        threading.Thread(target=cls.server.serve_forever, daemon=True).start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        cls.folder.cleanup()

    def setUp(self):
        for name in FILES:
            shutil.copyfile(REPO / name, self.root / name)
        shutil.rmtree(self.root / ".studio", ignore_errors=True)
        shutil.rmtree(self.root / "build", ignore_errors=True)
        self.db = self.get("/api")

    def request(self, method, path, body=None, token=None):
        link = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=20)
        headers = {"X-Studio": token or getattr(self, "db", {}).get("token", "")}
        link.request(method, path, None if body is None else json.dumps(body), headers)
        reply = link.getresponse()
        raw = reply.read()
        link.close()
        return reply.status, raw

    def get(self, path):
        status, raw = self.request("GET", path)
        self.assertEqual(status, 200, raw[:300])
        return json.loads(raw)

    def post(self, body, status=200, path="/save"):
        code, raw = self.request("POST", path, body)
        self.assertEqual(code, status, raw[:300])
        return json.loads(raw)

    def bytes(self, name):
        return (self.root / f"godot/run/{name}.gd").read_bytes()

    def card(self, key, **edits):
        return dict(kind="card", id=key, version=self.db["version"], record={**self.db["cards"][key], **edits})

    def pick(self, offer, build, picked=0, weapon="Carbine", source="automatic", levels=None, version=None):
        return {"kind": "pick", "version": version or self.db["preferences"]["version"], "catalogue": self.db["version"],
                "ids": offer, "levels": levels or [build.get(key, 0) + 1 for key in offer], "picked": offer[picked],
                "source": source, "weapon": weapon, "class": "glitch", "build": build, "favour": ""}

    def draw(self, status=200, **state):
        return self.post({"catalogue": self.db["version"], "levels": self.db["levels"]["version"], "weapon": "Carbine",
                          "class": "glitch", "build": {}, "favour": "", **state}, status, "/offer")

    def changed_lines(self, name):
        before = (REPO / f"godot/run/{name}.gd").read_bytes().splitlines(True)
        after = self.bytes(name).splitlines(True)
        self.assertEqual(len(before), len(after))
        return [i for i, pair in enumerate(zip(before, after)) if pair[0] != pair[1]]

    def test_pages_and_token(self):
        for path in ("/", "/studio.js", "/progress.js", "/compare.js", "/style.css"):
            self.assertEqual(self.request("GET", path)[0], 200, path)
        self.assertEqual(self.request("POST", "/save", {}, "wrong")[0], 403)

    def test_saving_without_edits_keeps_every_byte(self):
        before = {name: (self.root / name).read_bytes() for name in DATA}
        for key in self.db["cards"]:
            self.post(self.card(key))
        for kind, part in (("evolution", "evolutions"), ("part", "parts")):
            for key, record in self.db[part]["data"].items():
                self.post(dict(kind=kind, id=key, version=self.db[part]["version"], record=record))
        self.post(dict(kind="levels", version=self.db["levels"]["version"], record=self.db["levels"]["data"]))
        for name, raw in before.items():
            self.assertEqual((self.root / name).read_bytes(), raw, name)

    def test_windows_line_endings_survive(self):
        path = self.root / "godot/run/evolutions.gd"
        raw = path.read_bytes().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
        path.write_bytes(raw)
        self.db = self.get("/api")
        record = self.db["evolutions"]["data"]["emp"]
        record["tiers"][0]["stats"]["delay"] = 3
        self.post(dict(kind="evolution", id="emp", version=self.db["evolutions"]["version"], record=record))
        after = path.read_bytes()
        self.assertEqual(after.count(b"\n"), after.count(b"\r\n"))
        self.assertEqual(sum(a != b for a, b in zip(raw.splitlines(), after.splitlines())), 1)

    def test_card_edit_changes_one_line_and_keeps_a_backup(self):
        before = self.bytes("catalogue")
        stats = {**self.db["cards"]["rapid_fire"]["stats"], "rate_pct": [16, 31, 46.5, 61]}
        reply = self.post(self.card("rapid_fire", rarity="Epic", weight=80, stats=stats, guns=["Carbine"],
                                    tags=["rate", "shots"], needs=["crit", "precision"]))
        self.assertEqual(len(self.changed_lines("catalogue")), 1)
        card = self.get("/api")["cards"]["rapid_fire"]
        self.assertEqual((card["rarity"], card["weight"], card["stats"], card["guns"], card["needs"]),
                         ("Epic", 80, stats, ["Carbine"], ["crit", "precision"]))
        self.assertEqual(reply["revisions"]["rapid_fire"], self.get("/api")["revisions"]["rapid_fire"])
        backups = list((self.root / "build/studio-history").iterdir())
        self.assertEqual([path.read_bytes() for path in backups], [before])
        self.post(self.card("rapid_fire"), 409)

    def test_exclusions_are_saved_on_both_cards(self):
        self.post(self.card("bandwidth", excludes=["amplification"]))
        cards = self.get("/api")["cards"]
        self.assertEqual(cards["amplification"]["excludes"], ["bandwidth"])
        self.assertEqual(cards["unstable_energy"]["excludes"], [])
        self.assertEqual(len(self.changed_lines("catalogue")), 3)

    def test_card_validation(self):
        before = self.bytes("catalogue")
        for key, edits in [
            ("rapid_fire", dict(rarity="Evolution")), ("rapid_fire", dict(family="Shots")),
            ("rapid_fire", dict(stats={"rate_pct": [1, 2, 3, 4, 5]})), ("rapid_fire", dict(stats={"rate_pct": []})),
            ("rapid_fire", dict(stats={"rate_pct": ["1"]})), ("rapid_fire", dict(stats={"rate_pct": [9999]})),
            ("rapid_fire", dict(text="Fire faster.")), ("rapid_fire", dict(text="Fire {rate_pct}% {nope}.")),
            ("rapid_fire", dict(name="")), ("rapid_fire", dict(name="A\nB")), ("rapid_fire", dict(levels=9)),
            ("rapid_fire", dict(guns=["Cannon"])), ("rapid_fire", dict(tags=["Two Words"])),
            ("rapid_fire", dict(needs=["nothing"])), ("rapid_fire", dict(excludes=["rapid_fire"])),
            ("rapid_fire", dict(mods=[["fire_rate", "more", "rate_pct"]])),
            ("rapid_fire", dict(mods=[["fire_rate", "add", "nope"]])),
            ("rapid_fire", dict(mods=[["fire_rate", "add", "rate_pct", "asleep"]])),
            ("rapid_fire", dict(weight=-1)), ("rapid_fire", dict(weight=True)),
            ("quick_compile", dict(stats={"cooldown_pct": [50, 80, 100]})),
        ]:
            self.post(self.card(key, **edits), 400)
        # Crit cards need the tag, so it has to stay somewhere.
        for key in ("critical_failure", "interrupt"):
            self.db = self.get("/api")
            self.post(self.card(key, tags=[]))
        self.db = self.get("/api")
        self.post(self.card("fatal_error", tags=[]))
        self.db = self.get("/api")
        self.post(self.card("precision", tags=[]), 400)
        self.assertEqual(before.count(b"\n"), self.bytes("catalogue").count(b"\n"))

    def test_evolutions_and_parts(self):
        record = self.db["evolutions"]["data"]["carbine"]
        record["tiers"][2]["stats"]["damage"] = 230.5
        record["tiers"][2]["text"] += " Test."
        self.post(dict(kind="evolution", id="carbine", version=self.db["evolutions"]["version"], record=record))
        self.assertEqual(len(self.changed_lines("evolutions")), 1)
        self.assertEqual(self.get("/api")["evolutions"]["data"]["carbine"], record)
        part = self.db["parts"]["data"]["emp"]
        part["stats"]["cooldown"] = 8
        self.post(dict(kind="part", id="emp", version=self.db["parts"]["version"], record=part))
        self.assertEqual(len(self.changed_lines("classes")), 1)
        self.db = self.get("/api")
        for kind, key, store, edit in [
            ("evolution", "carbine", "evolutions", lambda r: r.update(owner="EMP")),
            ("evolution", "carbine", "evolutions", lambda r: r["tiers"].pop()),
            ("evolution", "carbine", "evolutions", lambda r: r["tiers"][0]["stats"].update(hits=0)),
            ("evolution", "carbine", "evolutions", lambda r: r["tiers"][0].update(text="No values.")),
            ("part", "emp", "parts", lambda r: r.update(name="Other")),
        ]:
            record = json.loads(json.dumps(self.db[store]["data"][key]))
            edit(record)
            self.post(dict(kind=kind, id=key, version=self.db[store]["version"], record=record), 400)

    def test_levels(self):
        def record(**edits):
            return dict(kind="levels", version=self.db["levels"]["version"],
                        record={**json.loads(json.dumps(self.db["levels"]["data"])), **edits})
        data = self.db["levels"]["data"]
        plans = json.loads(json.dumps(data["plans"]))
        plans["administration"]["targets"][0] = 9
        rarity = {**data["rarity"], "Epic": 12}
        for edits in (dict(max_level=20), dict(points_at=[6, 6]), dict(points_at=["6"]), dict(agent_share=2),
                      dict(rarity={"Common": 1}), dict(family={key: 0 for key in data["family"]}),
                      dict(plans={}), dict(owned_pull=None)):
            self.post(record(**edits), 400)
        self.assertEqual(self.changed_lines("levels"), [])
        self.post(record(first_step=120, rarity=rarity, plans=plans))
        self.assertEqual(len(self.changed_lines("levels")), 3)
        after = self.get("/api")["levels"]["data"]
        self.assertEqual((after["first_step"], after["rarity"], after["plans"]), (120, rarity, plans))

    def test_offers_follow_the_rules(self):
        cards = self.db["cards"]
        for _ in range(60):
            offer = self.draw()["offer"]
            self.assertEqual(len(set(offer)), 3)
            self.assertIn(cards[offer[0]]["family"], ("Weapon", "Exploit"))
            for key in offer:
                self.assertIn(cards[key]["guns"], ([], *[c["guns"] for c in cards.values() if "Carbine" in c["guns"]]))
                self.assertEqual(cards[key]["needs"], [])
        build = {"bandwidth": 1, "precision": 1, "rapid_fire": cards["rapid_fire"]["levels"]}
        seen = Counter(key for _ in range(300) for key in self.draw(build=build)["offer"])
        self.assertNotIn("unstable_energy", seen)
        self.assertNotIn("rapid_fire", seen)
        self.assertIn("fatal_error", seen)
        for _ in range(30):
            self.assertTrue(all(cards[key]["rarity"] in ("Epic", "Legendary") for key in self.draw(favour="Epic")["offer"]))
            self.assertTrue(all(cards[key]["family"] == "Movement" for key in self.draw(favour="Movement")["offer"][:2]))
        full = {key: card["levels"] for key, card in cards.items()}
        self.assertEqual(self.draw(build=full)["offer"], [])
        self.draw(400, build={"gone": 1})
        self.draw(409, catalogue="old")

    def test_picks_undo_and_reviews(self):
        offer = self.draw()["offer"]
        first = self.post(self.pick(offer, {}))
        self.assertEqual((first["entry"]["weapon"], first["entry"]["build"]), ("Carbine", {}))
        build = {offer[0]: 1}
        self.post(self.pick(offer, build, levels=[1, 1, 1], version=first["version"]), 400)
        self.post(self.pick(["personal_space"], {}, version=first["version"]), 400)
        manual = self.post(self.pick(["personal_space", "precision", "cache"], {}, source="manual", levels=[2, 3, 1],
                                     version=first["version"]))
        self.post(dict(kind="undo", version=manual["version"], catalogue=self.db["version"]))
        self.assertEqual(self.get("/api")["preferences"]["picks"], [first["entry"]])

        def review(decision):
            now = self.get("/api")
            return self.post(dict(kind="review", id="precision", decision=decision, catalogue=now["version"],
                                  version=now["preferences"]["version"]))
        review("Keep")
        self.post(self.card("precision", weight=90))
        self.assertEqual([r["decision"] for r in review("Rework")["pastReviews"]], ["Keep"])

    def test_old_preferences_are_kept(self):
        old = {"time": "2026-12-24T06:12:28+00:00", "picked": "split_round", "source": "automatic", "offered": [
            dict(id=key, name=self.db["legacy"][key]["card"]["name"], level=1, revision=self.db["legacy"][key]["revision"])
            for key in ("split_round", "air_miles", "quick_step")]}
        path = self.root / ".studio/preferences.json"
        path.parent.mkdir()
        path.write_text(json.dumps({"picks": [old], "reviews": {}}), encoding="utf-8")
        version = self.get("/api")["preferences"]["version"]
        self.post(dict(kind="undo", version=version, catalogue=self.db["version"]), 400)
        self.post(self.pick(self.draw()["offer"], {}, version=version))
        self.assertEqual(json.loads(path.read_text(encoding="utf-8"))["picks"][0], old)

    def test_recordings(self):
        start = {"type": "start", "source": "human_solo", "format": 1, "id": "AAAAAA", "utc": "2026-12-24T00:00:00Z"}

        def write(name, *rows):
            lines = [json.dumps(row, separators=(",", ":")) for row in (start, *rows)]
            (self.runs / name).write_text("\n".join(lines) + "\n", encoding="utf-8")
        choice = {"type": "choice", "space": 1, "kind": "upgrade", "levels": {"rapid_fire": 1}, "selected": 0}
        options = ["rapid_fire", "split_round", "quick_step"]
        current = ["rapid_fire", "precision", "cache"]
        write("1-old.jsonl", {**choice, "options": options})
        write("2-new.jsonl", {**choice, "options": current, "cards": {key: self.db["cards"][key] for key in current}})
        write("3-bad.jsonl", {**choice, "options": ["unheard_of"]})
        try:
            found = self.get("/recorded")
            self.assertEqual((found["runs"], found["skipped"]), (2, ["3-bad.jsonl"]))
            old, new = found["picks"]
            for offer in old["offered"]:
                was = self.db["legacy"][offer["id"]]
                self.assertEqual((offer["name"], offer["revision"]), (was["card"]["name"], was["revision"]))
                self.assertNotEqual(offer["revision"], self.db["revisions"].get(offer["id"]))
            for offer in new["offered"]:
                self.assertEqual(offer["revision"], self.db["revisions"][offer["id"]])
            saved = (self.root / ".studio/recorded-picks.json").read_bytes()
            self.post(self.card("rapid_fire", weight=50))
            self.get("/recorded")
            self.assertEqual((self.root / ".studio/recorded-picks.json").read_bytes(), saved)
        finally:
            for path in self.runs.iterdir():
                path.unlink()

    def test_document(self):
        text = self.db["design"]["text"] + "\nTest line.\n"
        self.post(dict(kind="doc", version=self.db["design"]["version"], text=text))
        self.assertEqual(self.get("/api")["design"]["text"], text)
        self.post(dict(kind="doc", version=self.db["design"]["version"], text=text), 409)


if __name__ == "__main__":
    unittest.main()
