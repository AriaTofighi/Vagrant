"""Run the headless checks side by side, faster than real time.

    python tools/check.py              every check
    python tools/check.py changed      only checks for files edited since they last passed
    python tools/check.py hunt hover   only checks whose names contain these words

Set GODOT to the editor's path if it is not in the default Windows location,
and CHECK_WORKERS to change how many run at once.
"""
import fnmatch
import hashlib
import json
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PROJECT = ROOT / "godot"
GODOT = os.environ.get("GODOT") or str(Path(os.environ.get("LOCALAPPDATA", ""))
    / "Programs/Godot/4.8-stable/Godot_v4.8-stable_win64_console.exe")
# Long checks, split into parts that do not depend on each other. Each part pays
# about two seconds to start, so keep them longer than that.
PARTS = {
    "hunt_check": ["start lessons scrap map", "waves", "guards crates", "cards", "dev contracts", "unlocks", "run",
        "trespass", "paths", "breaking resisting", "routes2", "routes3", "eviction",
        "CONSTABLE0 CONSTABLE1", "BAILIFF0 BAILIFF1", "RUNNER0 RUNNER1", "WITNESS0 WITNESS1", "INFORMANT0 INFORMANT1",
        "SURVEYOR0 SURVEYOR1", "TURNKEY0 TURNKEY1", "MAGISTRATE0 MAGISTRATE1", "LOCKSMITH0 LOCKSMITH1"],
    "arena_run_check": ["offers seeds tricks loadout falloff weapon_lock passives", "air_attacks",
        "survival triggers shots levels combos salvage", "top_levels dives grapple removed", "constable loss cleanup strikes"],
    "gun_check": ["offers flight follow rail runaway carbine_mods slug double shotgun_mods cleanup",
        "swarm party_line locator_mods sinkhole break_clause blaster_mods",
        "soak:Carbine", "soak:Shotgun", "soak:Locator", "soak:Blaster"],
    "coop_check": ["session leaving", "fight rescue", "world", "spaces", "finale", "copies0", "copies1", "copies2"],
    "online_check": ["session", "lobby", "away"],
    "arsenal_check": ["selection model damage_rates seeking crowd", "blast flak cover flight kills"],
}
# What "changed" runs for each file. The first match wins, and a file with no
# match runs everything. A check's own script always runs that check. This is a
# shortcut for working on something, so finish with a full run.
AREAS = [
    ("update/*", "update"),
    ("network/*", "coop online"),
    ("player/stand_in.gd", "coop"),
    ("ui/coop_page.gd", "title"),
    ("addons/webrtc_native/*", "online"),
    ("ui/pause.gd", "settings title hunt_check:dev"),
    ("ui/main_menu.gd", "title settings"),
    ("ui/title_stage.gd", "title"),
    ("ui/pilot*", ""),
    ("ui/hud.gd", "hunt_check:start momentum loitering"),
    ("ui/gun_outlines.gd", "hunt_check:cards arsenal"),
    ("ui/glyphs.gd", "hunt_check:cards"),
    ("ui/build_sheet.gd", "hunt_check:cards hunt_check:start controller"),
    ("run/lessons.gd", "hunt_check:start"),
    ("run/scrap.gd", "hunt_check:scrap arena_run"),
    ("art/scenery.gd", "hunt_check:start hunt_check:trespass hunt_check:breaking hunt_check:eviction"),
    ("art/ward.gdshader", "hunt_check:guards"),
    ("ui/agent_symbol.gd", "hunt_check:cards"),
    ("ui/upgrade_symbol.gd", "hunt_check:cards"),
    ("ui/run_screen.gd", "hunt_check:cards hunt_check:start arena_run"),
    ("run/*", "coop arena_run gun hunt_check:start hunt_check:run hunt_check:cards hunt_check:contracts hunt_check:unlocks progression title settings"),
    ("combat/weapon.gd", "arsenal gun range arena_run"),
    ("combat/rounds.gd", "arsenal gun"),
    ("combat/bullets.gd", "gun range coop_check:fight"),
    ("combat/hunt.gd", "hunt coop"),
    ("combat/districts.gd", "hunt"),
    ("combat/grounds.gd", "hunt"),
    ("combat/watchtower.gd", "hunt"),
    ("trespass.gd", "hunt"),
    ("breaking_in.gd", "hunt_check:breaking hunt_check:routes hunt_check:run"),
    ("resisting.gd", "hunt_check:breaking hunt_check:routes hunt_check:run"),
    ("eviction.gd", "hunt_check:eviction hunt_check:run"),
    ("combat/vaults.gd", "hunt_check:breaking hunt_check:routes hunt_check:run"),
    ("combat/blocks.gd", "hunt_check:breaking hunt_check:routes hunt_check:run"),
    ("combat/premises.gd", "hunt_check:eviction hunt_check:run"),
    ("combat/shutter.gd", "hunt_check:breaking hunt_check:eviction"),
    ("combat/moving_walls.gd", "hunt_check:breaking hunt_check:eviction"),
    ("combat/enemies/bailiff.gd", "hunt_check:BAILIFF catalog"),
    ("combat/enemies/surveyor.gd", "hunt_check:SURVEYOR hunt_check:LOCKSMITH catalog"),
    ("combat/enemies/locksmith.gd", "hunt_check:LOCKSMITH catalog"),
    ("combat/enemies/landlord.gd", "hunt_check:eviction catalog"),
    ("combat/enemies/runner.gd", "hunt_check:RUNNER hunt_check:trespass catalog"),
    ("combat/enemies/informant.gd", "hunt_check:INFORMANT catalog"),
    ("combat/enemies/magistrate.gd", "hunt_check:MAGISTRATE catalog"),
    ("combat/cache.gd", "hunt"),
    ("player/controls.gd", "controller settings hover"),
    ("combat/sound.gd", "score impact"),
    ("audio/*", "score"),
    ("art/constable.glb", "hunt_check:CONSTABLE catalog"),
    ("art/bailiff.glb", "hunt_check:BAILIFF catalog"),
    ("art/runner.glb", "hunt_check:RUNNER catalog"),
    ("art/witness.glb", "hunt_check:WITNESS catalog"),
    ("art/informant.glb", "hunt_check:INFORMANT catalog"),
    ("art/surveyor.glb", "hunt_check:SURVEYOR catalog"),
    ("art/turnkey.glb", "hunt_check:TURNKEY catalog"),
    ("art/magistrate.glb", "hunt_check:MAGISTRATE catalog"),
    ("art/locksmith.glb", "hunt_check:LOCKSMITH catalog"),
    ("art/landlord*.glb", "hunt_check:eviction catalog"),
    ("art/strider.glb", "strider score catalog encounter"),
    ("art/kestrel.glb", "kestrel score catalog encounter"),
    ("art/warden.glb", "warden score catalog encounter"),
    ("art/skitterer.glb", "score catalog"),
    ("art/weaver.glb", "score catalog"),
    ("combat/enemies/strider.gd", "strider catalog encounter hunt_check:CONSTABLE"),
    ("combat/enemies/kestrel.gd", "kestrel catalog encounter hunt_check:WITNESS"),
    ("combat/enemies/warden.gd", "warden catalog encounter hunt_check:TURNKEY"),
    ("combat/enemies/constable.gd", "hunt arena_run catalog gun_check:soak"),
    ("combat/enemies/witness.gd", "hunt catalog gun_check:soak"),
    ("combat/enemies/turnkey.gd", "hunt catalog gun_check:soak"),
    ("tools/*_check.gd", ""),
    ("tools/*", "freestyle benchmark"),
    ("*.uid", ""),
    ("*.import", ""),
]
SOURCES = {".gd", ".tscn", ".tres", ".gdshader", ".godot", ".glb", ".cfg", ".uid", ".import"}
STATE = PROJECT / ".godot" / "check_state.json"
TIMEOUT = 240
# Past about ten, more processes only slow each other down on 8 cores.
WORKERS = int(os.environ.get("CHECK_WORKERS") or max(1, min(10, (os.cpu_count() or 2) * 5 // 8)))
# A running editor or game comes first.
PRIORITY = getattr(subprocess, "BELOW_NORMAL_PRIORITY_CLASS", 0)
# Godot lists everything still alive when a check stops early.
NOISE = re.compile(r"[Ll]eaked|~Dependency|still in use at exit|PagedAllocator|at: (cleanup|clear|_free_rids) ")
BAD = re.compile(r"SCRIPT ERROR|Parse Error|^\s*FAIL|\bFAIL\b", re.M)


def run(name, part):
    # --fixed-fps lets Godot step as fast as it can. The simulation is the same.
    command = [GODOT, "--headless", "--fixed-fps", "120", "--path", str(PROJECT),
        "--script", f"res://tools/{name}.gd"]
    if part:
        command += ["--", *part.split()]
    began = time.monotonic()
    try:
        done = subprocess.run(command, capture_output=True, text=True, encoding="utf-8",
            errors="replace", timeout=TIMEOUT, creationflags=PRIORITY)
        output, code = done.stdout + done.stderr, done.returncode
    except subprocess.TimeoutExpired:
        output, code = f"Stopped after {TIMEOUT} s", 1
    ok = code == 0 and not BAD.search(output)
    return ok, time.monotonic() - began, output


def fingerprints():
    found = {}
    for folder, inside, files in os.walk(PROJECT):
        inside[:] = [name for name in inside if not name.startswith(".")]
        for name in files:
            path = Path(folder) / name
            if path.suffix in SOURCES:
                found[path.relative_to(PROJECT).as_posix()] = hashlib.sha1(path.read_bytes()).hexdigest()
    return found


def touches(file, job):
    """Whether an edit to this file calls for this job."""
    name, part = job
    if file == f"tools/{name}.gd":
        return True
    for pattern, wanted in AREAS:
        if fnmatch.fnmatch(file, pattern):
            for want in wanted.split():
                check, _, piece = want.partition(":")
                if check in name and piece in part:
                    return True
            return False
    return True


def main():
    words = sys.argv[1:]
    try:
        state = json.loads(STATE.read_text())
    except (OSError, ValueError):
        state = {}
    names = sorted(path.stem for path in (PROJECT / "tools").glob("*_check.gd"))
    jobs = [(name, part) for name in names for part in PARTS.get(name, [""])]
    now = fingerprints()
    if words == ["changed"]:
        def stale(job):
            # Compare with the files as they were when this job last passed.
            before = state.get(" ".join(job), {}).get("files")
            if before is None:
                return True
            edited = [file for file in now.keys() | before.keys() if now.get(file) != before.get(file)]
            return any(touches(file, job) for file in edited)
        jobs = [job for job in jobs if stale(job)]
        if not jobs:
            sys.exit(print("Nothing to check since the last pass."))
    elif words:
        jobs = [job for job in jobs if any(word in " ".join(job) for word in words)]
        if not jobs:
            sys.exit("No check matches.")
    # Longest first, so nothing long is left running alone at the end.
    jobs.sort(key=lambda job: -state.get(" ".join(job), {}).get("seconds", 999))
    began = time.monotonic()
    failed = 0
    with ThreadPoolExecutor(WORKERS) as pool:
        waiting = {pool.submit(run, *job): job for job in jobs}
        for future in as_completed(waiting):
            job = waiting[future]
            ok, seconds, output = future.result()
            print(f"{'pass' if ok else 'FAIL'}  {seconds:5.1f} s  {' '.join(job)}", flush=True)
            if ok:
                state[" ".join(job)] = {"seconds": round(seconds, 1), "files": now}
            else:
                state.pop(" ".join(job), None)
                failed += 1
                lines = [line for line in output.splitlines() if not NOISE.search(line)]
                print("\n".join("      " + line for line in lines[-25:]), flush=True)
    STATE.parent.mkdir(exist_ok=True)
    STATE.write_text(json.dumps(state))
    print(f"{len(jobs) - failed} of {len(jobs)} passed in {time.monotonic() - began:.0f} s")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
