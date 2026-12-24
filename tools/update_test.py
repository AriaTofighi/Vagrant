"""Run whole updates between real programs, on Windows.

    python tools/update_test.py

Builds a tiny game around godot/update, serves releases from this computer and
lets it update itself: a good release, one that fails to start, a changed
download and a feed signed with another key. Takes about a minute. Small
windows appear minimized while it runs.
"""
import hashlib
import http.server
import json
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import zipfile
from concurrent.futures import ThreadPoolExecutor
from functools import partial
from pathlib import Path

from check import GODOT, PROJECT, ROOT

ENGINE = Path(GODOT.replace("_console.exe", ".exe"))
STUB = '''extends Node
const Updater = preload("res://update/updater.gd")
func note(text: String) -> void:
	var path := OS.get_executable_path().get_base_dir().path_join("log.txt")
	var file := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	file.seek_end()
	file.store_line(ProjectSettings.get_setting("application/config/version") + " " + text)
	file.close()
func _ready() -> void:
	if ProjectSettings.get_setting("application/config/version") == "3.0.0":
		OS.kill(OS.get_process_id())
	note("start")
	var updater := Updater.new()
	updater.offered.connect(func(version: String, restart: bool) -> void:
		note(("restart " if restart else "link ") + version)
		if restart and updater.accept():
			get_tree().quit())
	add_child(updater)
	get_tree().create_timer(12.0).timeout.connect(func() -> void:
		note("end")
		get_tree().quit())
'''


def godot(*args):
    done = subprocess.run([GODOT, "--headless", *map(str, args)], capture_output=True, text=True,
        encoding="utf-8", errors="replace", timeout=120)
    if done.returncode:
        sys.exit(done.stdout + done.stderr)
    return done.stdout


def make_pack(work, version, feed, public):
    """The tiny game as one version, as a .pck."""
    project = work / f"project-{version}-{feed.split('/')[-2]}"
    shutil.copytree(PROJECT / "update", project / "update")
    (project / "stub.gd").write_text(STUB)
    (project / "practice.tscn").write_text('[gd_scene load_steps=2 format=3]\n'
        '[ext_resource type="Script" path="res://stub.gd" id="1"]\n[node name="S" type="Node"]\nscript = ExtResource("1")\n')
    (project / "project.godot").write_text('config_version=5\n[application]\nconfig/name="UpdateTest"\n'
        f'config/version="{version}"\nrun/main_scene="res://update/boot.tscn"\n'
        '[display]\nwindow/size/viewport_width=320\nwindow/size/viewport_height=200\nwindow/size/mode=1\nwindow/size/no_focus=true\n'
        f'[update]\nfeed="{feed}"\npage="http://127.0.0.1/"\npublic_key="{public}"\n'
        '[rendering]\nrenderer/rendering_method="gl_compatibility"\n')
    shutil.copy(PROJECT / "export_presets.cfg", project)
    godot("--path", project, "--import")
    pack = project / "Vagrant.pck"
    godot("--path", project, "--export-pack", "Windows x64", pack)
    return pack


def scenario(work, port, public, key, name, version, spoil, wanted):
    served = work / "web" / name
    served.mkdir(parents=True)
    feed = f"http://127.0.0.1:{port}/{name}/update.json"
    before = make_pack(work, "1.0.0", feed, public)
    after = make_pack(work, version, feed, public)
    archive = served / "game.zip"
    with zipfile.ZipFile(archive, "w") as z:
        z.write(ENGINE, "Vagrant.exe")
        z.write(after, "Vagrant.pck")
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    payload = work / f"{name}.json"
    payload.write_text(json.dumps({"version": version, "url": f"http://127.0.0.1:{port}/{name}/game.zip",
        "size": archive.stat().st_size, "sha256": "0" * 64 if spoil == "download" else digest}))
    godot("--path", before.parent, "--script", work / "sign.gd", "--", payload, key, served / "update.json")
    # An accent and a space, as in many Windows user folders.
    game = work / f"Jeux é {name}"
    game.mkdir()
    shutil.copy(ENGINE, game / "Vagrant.exe")
    shutil.copy(before, game / "Vagrant.pck")
    subprocess.Popen([game / "Vagrant.exe"], cwd=game)
    log = game / "log.txt"
    deadline = time.monotonic() + 90
    while time.monotonic() < deadline and not (log.exists() and "end" in log.read_text()):
        time.sleep(.5)
    time.sleep(2)
    lines = log.read_text().splitlines() if log.exists() else []
    same = (game / "Vagrant.pck").read_bytes() == (after if version == "2.0.0" and not spoil else before).read_bytes()
    left = sorted(p.name for p in (game / "update-files").iterdir())
    ok = lines == wanted and same
    print(f"{'pass' if ok else 'FAIL'}  {name}: {lines}  right files: {same}  left over: {left}", flush=True)
    return ok


def main():
    work = Path(tempfile.mkdtemp(prefix="vagrant-update-"))
    # The checker's signing is separate from tools/release.gd, so it can sign with any key.
    (work / "sign.gd").write_text('''extends SceneTree
const Updater = preload("res://update/updater.gd")
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var key := CryptoKey.new()
	key.load(args[1])
	var payload := FileAccess.get_file_as_bytes(args[0])
	var signature := Crypto.new().sign(HashingContext.HASH_SHA256, Updater.digest(payload), key)
	FileAccess.open(args[2], FileAccess.WRITE).store_string(JSON.stringify({"payload": Marshalls.raw_to_base64(payload), "signature": Marshalls.raw_to_base64(signature)}))
	quit()
''')
    publics = []
    for name in ["real", "other"]:
        text = godot("--path", PROJECT, "--script", ROOT / "tools" / "release.gd", "--", "key", work / f"{name}.pem")
        publics.append(text[text.index("-----BEGIN"):].strip() + "\n")

    class Quiet(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *args):
            pass
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), partial(Quiet, directory=str(work / "web")))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    run = partial(scenario, work, server.server_port, publics[0])
    jobs = [
        ("real", "good", "2.0.0", "", ["1.0.0 start", "1.0.0 restart 2.0.0", "2.0.0 start", "2.0.0 end"]),
        ("real", "broken", "3.0.0", "", ["1.0.0 start", "1.0.0 restart 3.0.0", "1.0.0 start", "1.0.0 link 3.0.0", "1.0.0 end"]),
        ("real", "changed", "2.0.0", "download", ["1.0.0 start", "1.0.0 link 2.0.0", "1.0.0 end"]),
        ("other", "forged", "2.0.0", "key", ["1.0.0 start", "1.0.0 end"]),
    ]
    try:
        with ThreadPoolExecutor(4) as pool:
            results = list(pool.map(lambda job: run(work / f"{job[0]}.pem", *job[1:]), jobs))
    finally:
        server.shutdown()
        shutil.rmtree(work, ignore_errors=True)
    sys.exit(0 if all(results) else 1)


if __name__ == "__main__":
    main()
