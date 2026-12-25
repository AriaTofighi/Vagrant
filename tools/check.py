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
    "hunt_check": ["start lessons scrap map", "waves", "guards crates stranded", "cards", "dev contracts", "unlocks", "run"],
    "arena_run_check": ["seeds tricks loadout falloff weapon_lock passives", "air_attacks",
        "survival triggers shots criticals exploits chains", "dives removed", "loss cleanup dash_rest"],
    "space_check": ["server_central", "memory_lane", "the_white_room"],
    "memory_lane_check": ["rule surge", "routes buses", "crowd", "savant"],
    "gun_check": ["flight follow pierce carbine_mods double shotgun_mods cleanup",
        "volley bow bow_mods sinkhole blaster_mods",
        "soak:Carbine", "soak:Shotgun", "soak:Bow", "soak:Blaster"],
    "build_check": ["curve data stacking distributions order budget choices", "offers", "emp field statuses dash copies desync",
        "carbine shotgun bow blaster limits reset dev", "soak"],
    "coop_check": ["session leaving", "fight rescue", "world", "spaces", "finale", "copies0", "copies1", "copies2"],
    "online_check": ["session", "lobby", "away"],
    "arsenal_check": ["selection model damage_rates draw crowd", "blast flak cover flight kills"],
}
# What "changed" runs for each file. The first match wins, and a file with no
# match runs everything. A check's own script always runs that check. This is a
# shortcut for working on something, so finish with a full run.
AREAS = [
    ("update/*", "update"),
    ("network/*", "coop online"),
    ("player/stand_in.gd", "coop"),
    ("ui/class_choice.gd", "class_menu title"),
    ("ui/coop_page.gd", "title class_menu"),
    ("addons/webrtc_native/*", "online"),
    ("ui/pause.gd", "settings title hunt_check:dev"),
    ("ui/main_menu.gd", "title settings class_menu"),
    ("ui/title_*", "title"),
    ("ui/pilot*", ""),
    ("ui/hud.gd", "hunt_check:start momentum opening"),
    ("ui/gun_outlines.gd", "hunt_check:cards arsenal"),
    ("ui/glyphs.gd", "hunt_check:cards"),
    ("ui/card_face.gd", "hunt_check:cards"),
    ("ui/upgrade_picture.gd", "hunt_check:cards build"),
    ("art/upgrade_art.gd", "hunt_check:cards build"),
    ("ui/upgrade_tiles.gd", "hunt_check:cards"),
    ("ui/build_sheet.gd", "coop_check:session hunt_check:cards hunt_check:start controller"),
    ("run/lessons.gd", "hunt_check:start class_menu"),
    ("run/scrap.gd", "hunt_check:scrap arena_run"),
    ("art/ward.gdshader", "hunt_check:guards"),
    ("ui/agent_symbol.gd", "hunt_check:cards"),
    ("ui/upgrade_symbol.gd", "hunt_check:cards"),
    ("ui/run_screen.gd", "hunt_check:cards hunt_check:start arena_run"),
    ("run/*", "coop arena_run gun build hunt_check:start hunt_check:run hunt_check:cards hunt_check:contracts hunt_check:unlocks progression title settings"),
    ("combat/source.gd", "build arena_run gun"),
    ("combat/weapon.gd", "arsenal gun range arena_run build"),
    ("combat/rounds.gd", "arsenal gun build"),
    ("combat/stuck_arrows.gd", "gun"),
    ("art/bow.gd", "arsenal gun"),
    ("combat/bullets.gd", "gun range coop_check:fight"),
    ("combat/hunt.gd", "hunt coop"),
    ("combat/districts.gd", "hunt"),
    ("spaces/server_*", "server_central space_check:server_central title"),
    ("spaces/memory_*", "memory_lane space_check:memory_lane title"),
    ("spaces/white_*", "white_room space_check:the_white_room title"),
    ("spaces/*", "space server_central memory_lane white_room hunt_check:run coop_check:spaces catalog course"),
    ("course.gd", "course benchmark hover catalog encounter kestrel strider warden title opening"),
    ("combat/squads.gd", "course encounter benchmark"),
    ("art/lowpoly.gd", "space title course"),
    ("art/retro*", "space title course"),
    ("combat/enemies/administrator.gd", "server_central space_check:server_central catalog coop_check:spaces"),
    ("combat/enemies/savant.gd", "memory_lane space_check:memory_lane catalog coop_check:spaces"),
    ("combat/enemies/oracle.gd", "white_room space_check:the_white_room catalog coop_check:finale"),
    ("combat/enemies/boss.gd", "space server_central memory_lane white_room coop_check:finale"),
    ("combat/cache.gd", "hunt"),
    ("player/controls.gd", "controller settings hover"),
    ("combat/sound.gd", "score impact"),
    ("audio/*", "score"),
    ("art/strider.glb", "strider score catalog encounter"),
    ("art/kestrel.glb", "kestrel score catalog encounter"),
    ("art/warden.glb", "warden score catalog encounter"),
    ("art/skitterer.glb", "score catalog"),
    ("art/weaver.glb", "score catalog"),
    ("combat/enemies/strider.gd", "strider catalog encounter"),
    ("combat/enemies/kestrel.gd", "kestrel catalog encounter"),
    ("combat/enemies/warden.gd", "warden catalog encounter"),
    ("tools/*_check.gd", ""),
    ("tools/*", "benchmark"),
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
