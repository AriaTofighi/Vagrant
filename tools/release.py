"""Build, check and sign a release. It publishes nothing.

    python tools/release.py

Set the version in project.godot and export_presets.cfg and commit first. The
files for GitHub go to build/release/v<version>. The signing key is
.vagrant-release/update-key.pem in your user folder, or VAGRANT_UPDATE_KEY.
"""
import hashlib
import json
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
import zipfile
from pathlib import Path

from check import GODOT, PROJECT, ROOT

REPO = "https://github.com/AriaTofighi/Vagrant"
KEY = Path(os.environ.get("VAGRANT_UPDATE_KEY") or Path.home() / ".vagrant-release" / "update-key.pem")
WINDOWS = ["Vagrant.exe", "Vagrant.pck", "libwebrtc_native.windows.template_release.x86_64.dll"]


def godot(*args):
    done = subprocess.run([GODOT, "--headless", "--path", str(PROJECT), *map(str, args)],
        capture_output=True, text=True, encoding="utf-8", errors="replace")
    if done.returncode:
        sys.exit((done.stdout + done.stderr)[-4000:])


def read_version():
    version = re.search(r'^config/version="([^"]+)"', (PROJECT / "project.godot").read_text(encoding="utf-8"), re.M)[1]
    presets = (PROJECT / "export_presets.cfg").read_text(encoding="utf-8")
    for name, wanted in [("file_version", version + ".0"), ("product_version", version + ".0"), ("short_version", version)]:
        found = re.search(rf'^application/{name}="([^"]*)"', presets, re.M)[1]
        if found != wanted:
            sys.exit(f"export_presets.cfg has {name} {found}, but the game is {version}.")
    return version


def check_windows(package):
    exe, pack = package.read("Vagrant.exe"), package.read("Vagrant.pck")
    start = struct.unpack_from("<I", exe, 60)[0]
    assert exe[start:start + 6] == b"PE\0\0\x64\x86", "Vagrant.exe is not for x64"
    assert pack.startswith(b"GDPC"), "Vagrant.pck is not a Godot pack"
    for part in [b"practice.tscn", b"boot.tscn", b"updater.gd", b"installer.gd", b"OFL.txt"]:
        assert part in pack, f"{part} is missing from the pack"


def check_mac(package, version):
    base = "Vagrant.app/Contents/"
    info = plistlib.loads(package.read(base + "Info.plist"))
    assert info["CFBundleShortVersionString"] == version
    name = base + "MacOS/" + info["CFBundleExecutable"]
    assert package.getinfo(name).external_attr >> 16 & 0o111, "the Mac program is not executable"


def check_private(package):
    home = str(Path.home()).lower()
    private = [home.encode(), home.replace("\\", "/").encode(), b"github_pat_", b"private key-----\nmii"]
    for entry in package.infolist():
        data = package.read(entry).lower().replace(b"\0", b"")
        assert not any(word in data for word in private), f"{entry.filename} holds something private"


def main():
    version = read_version()
    if not KEY.is_file():
        sys.exit(f"No signing key at {KEY}.")
    if subprocess.run(["git", "status", "--porcelain"], cwd=ROOT, capture_output=True, text=True).stdout.strip():
        sys.exit("Commit your changes first, so the release matches its tag.")
    out = ROOT / "build" / "release" / f"v{version}"
    if out.exists():
        sys.exit(f"{out} already exists. Move it away to build again.")
    parts = out / "parts"
    parts.mkdir(parents=True)

    godot("--import")
    godot("--export-release", "Windows x64", parts / "Vagrant.exe")
    godot("--export-release", "macOS", parts / "mac.zip")
    godot("--script", ROOT / "tools" / "release.gd", "--", "licenses", parts)
    licenses = [ROOT / "LICENSE", *sorted((PROJECT / "art" / "fonts").glob("*OFL.txt")), parts / "GODOT-LICENSE.txt",
        parts / "COPYRIGHT.txt", *sorted((PROJECT / "addons" / "webrtc_native").glob("LICENSE.*"))]
    readme = (ROOT / "README.md").read_text(encoding="utf-8")
    credits = readme[readme.index("## License and credits"):].replace("godot/art/fonts/", "")

    names = {"windows": f"Vagrant-v{version}-Windows-x64.zip", "mac": f"Vagrant-v{version}-macOS-universal.zip"}
    for platform, name in names.items():
        with zipfile.ZipFile(out / name, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as package:
            if platform == "windows":
                for file in WINDOWS:
                    package.write(parts / file, file)
            else:
                with zipfile.ZipFile(parts / "mac.zip") as mac:
                    for entry in mac.infolist():
                        package.writestr(entry, mac.read(entry))
            for file in licenses:
                package.write(file, "Licenses/" + file.name)
            package.writestr("Licenses/Credits.md", credits)
        with zipfile.ZipFile(out / name) as package:
            check_windows(package) if platform == "windows" else check_mac(package, version)
            check_private(package)

    archive = out / names["windows"]
    sums = {name: hashlib.sha256((out / name).read_bytes()).hexdigest() for name in names.values()}
    payload = parts / "payload.json"
    payload.write_text(json.dumps({"version": version, "url": f"{REPO}/releases/download/v{version}/{archive.name}",
        "size": archive.stat().st_size, "sha256": sums[archive.name]}))
    # This also reads the feed back with the key built into the game.
    godot("--script", ROOT / "tools" / "release.gd", "--", "sign", payload, KEY, out / "update.json")
    (out / "SHA256SUMS.txt").write_bytes("".join(f"{sums[name]}  {name}\n" for name in names.values()).encode())
    shutil.rmtree(parts)
    print(f"Ready in {out}. Attach all four files to release v{version}:")
    print(*sorted(path.name for path in out.iterdir()), sep="\n")


if __name__ == "__main__":
    main()
