"""Run the headless checks side by side, faster than real time.

    python tools/check.py              every check
    python tools/check.py quick        core gameplay, without network or stress tests
    python tools/check.py changed      only checks for files edited since they last passed
    python tools/check.py hunt climb   only checks whose names contain these words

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
SOAKS = ["soak:Carbine", "soak:Shotgun", "soak:Bow", "soak:Blaster"]
PARTS = {
    "hunt_check": ["start lessons scrap map", "waves", "guards crates stranded", "cards", "dev contracts", "unlocks", "run"],
    "arena_run_check": ["seeds moves loadout falloff weapon_lock passives air_attacks",
        "survival triggers shots criticals exploits chains dives removed loss cleanup dash_rest"],
    "space_check": ["server_central", "memory_lane", "the_white_room"],
    "memory_lane_check": ["rule surge", "routes buses", "crowd", "savant"],
    "white_room_check": ["map routes machines", "rule", "oracle"],
    "gun_check": ["flight follow pierce carbine_mods double shotgun_mods cleanup",
        "volley bow bow_mods sinkhole blaster_mods", *SOAKS],
    "build_check": ["curve data stacking distributions order budget choices", "offers", "emp field statuses dash copies desync",
        "carbine shotgun bow blaster limits reset dev", *SOAKS],
    "coop_check": ["session leaving", "fight rescue", "world", "spaces", "finale", "copies0", "copies1", "copies2"],
    "online_check": ["session", "lobby", "away"],
    "map_editor_check": ["files maths work", "hands title", "panel", "play"],
    "arsenal_check": ["selection model damage_rates draw crowd blast flak cover flight kills"],
}
# One trip through all three Spaces, plus focused checks of the controls,
# weapons, upgrades, loss, reset and scoring. Partial jobs keep their own cache keys.
QUICK = [
    ("hunt_check", "run"),
    ("opening_check", ""),
    ("reward_check", ""),
    ("roll_check", ""),
    ("gun_check", "flight double bow sinkhole"),
    ("arena_run_check", "seeds loss cleanup"),
    ("build_check", "curve data stacking choices"),
    ("progression_check", ""),
]
# The project allows 12 physics ticks per frame. These simulations step at
# 120 Hz and can skip intermediate draws. Keep UI and networking at 120 fps.
SIMULATIONS = {
    "arena_run_check", "arsenal_check", "benchmark_check", "build_check",
    "course_check", "encounter_check", "gun_check", "hunt_check",
    "memory_lane_check", "momentum_check", "opening_check", "pilot_check",
    "server_central_check", "space_check", "white_room_check",
}
# What "changed" runs for each file. The first match wins, and a file with no
# match runs everything. A check's own script always runs that check. This is a
# shortcut for local edits. See AGENTS.md for when to run the full suite.
AREAS = [
    ("update/*", "update"),
    ("network/*", "coop online"),
    ("player/stand_in.gd", "coop"),
    ("ui/class_choice.gd", "class_menu title"),
    ("ui/coop_page.gd", "title class_menu"),
    ("addons/webrtc_native/*", "online"),
    ("ui/pause.gd", "settings title hunt_check:dev map_editor"),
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
    ("ui/run_screen.gd", "hunt_check:cards hunt_check:start hunt_check:run arena_run controller"),
    ("tuning/progression.gd", "progression hunt_check:run coop_check:finale title settings"),
    ("run/run_seed.gd", "hunt_check:unlocks arena_run_check:seeds controller title coop_check:session"),
    ("run/*", "coop arena_run gun build hunt_check:start hunt_check:run hunt_check:cards hunt_check:contracts hunt_check:unlocks progression title settings"),
    ("combat/source.gd", "build arena_run gun"),
    ("combat/weapon.gd", "arsenal gun range arena_run build"),
    ("combat/rounds.gd", "arsenal gun build"),
    ("combat/stuck_arrows.gd", "gun"),
    ("art/bow.gd", "arsenal gun"),
    ("combat/bullets.gd", "gun range coop_check:fight"),
    ("combat/hunt.gd", "hunt coop"),
    ("combat/districts.gd", "hunt"),
    ("editor/*", "map_editor"),
    ("maps/*", "map_editor space server_central memory_lane white_room hunt_check:run coop_check:spaces catalog course"),
    ("spaces/pieces.gd", "map_editor space server_central memory_lane white_room hunt_check:run coop_check:spaces catalog course title"),
    ("spaces/map_file.gd", "map_editor space server_central memory_lane white_room hunt_check:run coop_check:spaces catalog course title"),
    ("spaces/server_*", "server_central space_check:server_central title"),
    ("spaces/memory_*", "memory_lane space_check:memory_lane title"),
    ("spaces/white_*", "white_room space_check:the_white_room title"),
    ("spaces/*", "space server_central memory_lane white_room hunt_check:run coop_check:spaces catalog course"),
    ("course.gd", "course benchmark catalog encounter kestrel strider warden title opening"),
    ("combat/squads.gd", "course encounter benchmark"),
    ("art/lowpoly.gd", "space title course"),
    ("art/retro*", "space title course"),
    ("combat/enemies/administrator.gd", "server_central space_check:server_central catalog coop_check:spaces"),
    ("combat/enemies/savant.gd", "memory_lane space_check:memory_lane catalog coop_check:spaces"),
    ("combat/enemies/oracle.gd", "white_room space_check:the_white_room catalog coop_check:finale"),
    ("combat/enemies/boss.gd", "space server_central memory_lane white_room coop_check:finale"),
    ("combat/cache.gd", "hunt"),
    ("player/controls.gd", "controller settings"),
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
    ("tools/pilot_build.gd", "pilot coop"),
    ("tools/pilot_*.gd", "pilot"),
    ("tools/arena_pilot.gd", "pilot"),
    ("tools/arena_tape.gd", "pilot"),
    ("tools/imitation.gd", "pilot"),
    ("tools/bare_game.gd", "pilot hunt course memory_lane white_room"),
    ("tools/*", "benchmark"),
    ("*.uid", ""),
    ("*.import", ""),
]
SOURCES = {".gd", ".tscn", ".tres", ".gdshader", ".godot", ".glb", ".cfg", ".json", ".uid", ".import"}
STATE = PROJECT / ".godot" / "check_state.json"
TIMEOUT = 240
# Keep two workers on small machines. Leave room for the editor on larger ones.
CPUS = getattr(os, "process_cpu_count", os.cpu_count)() or 2
WORKERS = int(os.environ.get("CHECK_WORKERS") or min(10, (CPUS * 5 + 7) // 8))
# A running editor or game comes first.
PRIORITY = getattr(subprocess, "BELOW_NORMAL_PRIORITY_CLASS", 0)
# Godot lists everything still alive when a check stops early.
NOISE = re.compile(r"[Ll]eaked|~Dependency|still in use at exit|PagedAllocator|at: (cleanup|clear|_free_rids) ")
BAD = re.compile(r"SCRIPT ERROR|Parse Error|^\s*FAIL|\bFAIL\b", re.M)


def run(name, part):
    # --fixed-fps lets Godot step as fast as it can. The simulation is the same.
    fps = "10" if name in SIMULATIONS and part != "cards" else "120"
    command = [GODOT, "--headless", "--fixed-fps", fps, "--path", str(PROJECT),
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
    if words == ["quick"]:
        jobs = QUICK.copy()
    elif words == ["changed"]:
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
    def duration(job):
        name, part = job
        # Start the expensive fights early even on a fresh checkout.
        long_run = (name in {"white_room_check", "coop_check", "memory_lane_check", "server_central_check"}
            or part == "run" or part.startswith("soak:"))
        return state.get(" ".join(job), {}).get("seconds", 30 if long_run else 5)
    jobs.sort(key=duration, reverse=True)
    print(f"Running {len(jobs)} jobs with up to {WORKERS} workers.", flush=True)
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
