"""Watch completed recordings for the lifetime of one running game."""

from datetime import datetime
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import traceback

from imitation_data import REVIEWED
from train_imitation import OUTPUT, ROOT, SCHEMA, TRAINING_POLICY, save

POLL_SECONDS = 5
STATE = OUTPUT / "monitor.json"


def game_alive(pid):
    if sys.platform == "win32":
        # A process handle identifies the original game even if Windows reuses its PID.
        import _winapi
        handle = _winapi.OpenProcess(0x00100000, False, pid)  # SYNCHRONIZE
        try:
            while _winapi.WaitForSingleObject(handle, 0) == _winapi.WAIT_TIMEOUT:
                yield
                if _winapi.WaitForSingleObject(handle, POLL_SECONDS * 1000) != _winapi.WAIT_TIMEOUT:
                    return
        finally:
            _winapi.CloseHandle(handle)
    else:
        while True:
            try:
                os.kill(pid, 0)
            except ProcessLookupError:
                return
            yield
            time.sleep(POLL_SECONDS)


def claim(file):
    # Multiple open game windows can watch. Only one may launch a training
    # pass at a time. The OS releases the lock when the file closes.
    if sys.platform == "win32":
        import msvcrt
        msvcrt.locking(file.fileno(), msvcrt.LK_NBLCK, 1)
    else:
        import fcntl
        fcntl.flock(file, fcntl.LOCK_EX | fcntl.LOCK_NB)


def update(folder, files, log):
    signature = {"folder": str(folder), "files": files, "schema": SCHEMA,
                 "training_policy": TRAINING_POLICY, "reviewed": REVIEWED.stat().st_mtime_ns if REVIEWED.is_file() else None,
                 "project": (ROOT / "godot/project.godot").stat().st_mtime_ns}
    with (OUTPUT / "monitor.lock").open("a+b") as lock:
        try:
            claim(lock)
        except OSError:
            return False
        try:
            previous = json.loads(STATE.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            previous = {}
        if previous.get("inputs") == signature:
            if previous.get("status") == "empty" or (
                    previous.get("status") == "ready" and (OUTPUT / "model.json").is_file()):
                return True
        save(STATE, {"inputs": signature, "status": "training"})
        print(datetime.now().isoformat(), "Training from completed recordings", file=log)
        # Release PyTorch and its training data between runs. New recordings
        # that finish during this pass are picked up on the next scan.
        result = subprocess.run(
            [sys.executable, "-u", str(ROOT / "tools/train_imitation.py"), "--automatic", "--folder", str(folder)],
            stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
            creationflags=subprocess.CREATE_NO_WINDOW if sys.platform == "win32" else 0,
        )
        status = {0: "ready", 3: "empty"}.get(result.returncode, "failed")
        save(STATE, {"inputs": signature, "status": status})
        print(datetime.now().isoformat(), status, file=log)
        return True


def monitor(pid, folder):
    OUTPUT.mkdir(parents=True, exist_ok=True)
    with (OUTPUT / "monitor.log").open("a", encoding="utf-8", buffering=1) as log:
        print(datetime.now().isoformat(), "Watching", folder, "for game", pid, file=log)
        last = None
        for _ in game_alive(pid):
            try:
                files = {}
                for path in folder.glob("*.jsonl"):
                    stat = path.stat()
                    files[path.name] = [stat.st_size, stat.st_mtime_ns]
                if files != last and (not files or update(folder, files, log)):
                    last = files
            except (OSError, ValueError):
                traceback.print_exc(file=log)
        print(datetime.now().isoformat(), "Game closed", pid, file=log)


if __name__ == "__main__":
    monitor(int(sys.argv[1]), Path(sys.argv[2]))
