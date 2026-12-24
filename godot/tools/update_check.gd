extends SceneTree

# Headless checks for the updater: which feeds count, unpacking, and putting
# files back. tools/update_test.py runs whole updates between real programs.
const Updater = preload("res://update/updater.gd")
const Installer = preload("res://update/installer.gd")
const ROOT := "user://update_check"
var failures := 0

func _initialize() -> void:
	var root := ProjectSettings.globalize_path(ROOT)
	Installer.remove_tree(root)
	versions()
	feeds()
	files(root)
	Installer.remove_tree(root)
	print("UPDATE_CHECK ", "PASS" if failures == 0 else "FAIL")
	quit(0 if failures == 0 else 1)

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func versions() -> void:
	expect(Updater.newer("0.3.1", "0.3.0") and Updater.newer("0.10.0", "0.9.9") and Updater.newer("1.0", "0.9.9"), "later versions count")
	expect(not Updater.newer("0.3.0", "0.3.0") and not Updater.newer("0.2.9", "0.3.0") and not Updater.newer("0.3", "0.3.0"), "the same or earlier do not")

func feeds() -> void:
	var crypto := Crypto.new()
	var key := crypto.generate_rsa(2048)
	var public := key.save_to_string(true)
	var release := {"version": "9.0.0", "url": "http://x/y.zip", "size": 4, "sha256": "ab"}
	var signed := feed(release, key)
	expect(Updater.read_feed(signed, public).get("version") == "9.0.0", "a signed feed reads")
	expect(Updater.read_feed(signed, crypto.generate_rsa(2048).save_to_string(true)).is_empty(), "another key does not")
	var outer: Dictionary = JSON.parse_string(signed.get_string_from_utf8())
	release.version = "9.0.1"
	outer.payload = Marshalls.raw_to_base64(JSON.stringify(release).to_utf8_buffer())
	expect(Updater.read_feed(JSON.stringify(outer).to_utf8_buffer(), public).is_empty(), "nor does an edited one")
	for junk in ["", "[]", "{}", "<html>", "{\"payload\":5,\"signature\":\"!\"}"]:
		expect(Updater.read_feed(junk.to_utf8_buffer(), public).is_empty(), "nor junk")
	expect(CryptoKey.new().load_from_string(ProjectSettings.get_setting("update/public_key"), true) == OK, "the game's own key loads")

func feed(release: Dictionary, key: CryptoKey) -> PackedByteArray:
	var payload := JSON.stringify(release).to_utf8_buffer()
	var signature := Crypto.new().sign(HashingContext.HASH_SHA256, Updater.digest(payload), key)
	return JSON.stringify({"payload": Marshalls.raw_to_base64(payload), "signature": Marshalls.raw_to_base64(signature)}).to_utf8_buffer()

func pack(root: String, contents: Dictionary) -> String:
	var archive := Installer.inside(root, "download.zip")
	var zip := ZIPPacker.new()
	zip.open(archive)
	for name: String in contents:
		zip.start_file(name)
		zip.write_file(str(contents[name]).to_utf8_buffer())
		zip.close_file()
	zip.close()
	return FileAccess.get_sha256(archive)

func files(root: String) -> void:
	DirAccess.make_dir_recursive_absolute(root)
	expect(not Installer.can_install(root), "a folder without the game is left alone")
	Installer.write(root.path_join("Vagrant.exe"), "old exe")
	Installer.write(root.path_join("Vagrant.pck"), "old pck")
	Installer.write(root.path_join("mine.txt"), "mine")
	expect(Installer.can_install(root), "a game folder can update")
	var next := {"Vagrant.exe": "new exe", "Vagrant.pck": "new pck", "Licenses/A.txt": "new"}
	pack(root, next)
	expect(not Installer.stage(root, "9", "0".repeat(64)) and not DirAccess.dir_exists_absolute(Installer.inside(root, "new")), "a changed download is thrown away")
	for name in ["../out.txt", "a/../../out.txt", "C:/out.txt", "/out.txt", "update-files/skip"]:
		var bad := next.duplicate()
		bad[name] = "x"
		expect(not Installer.stage(root, "9", pack(root, bad)), "no file lands at " + name)
	expect(not Installer.stage(root, "9", pack(root, {"Vagrant.exe": "x"})), "a download needs the whole game")
	expect(Installer.stage(root, "9", pack(root, next)), "a good download unpacks")
	Installer.tidy(root, "8")
	expect(Installer.read(Installer.inside(root, "ready")) == "9", "and waits for a restart")
	var moved := Installer.swap(root)
	expect(moved.size() == 3 and Installer.read(root.path_join("Vagrant.pck")) == "new pck" and Installer.read(root.path_join("Licenses/A.txt")) == "new", "every file is replaced")
	expect(Installer.read(root.path_join("mine.txt")) == "mine", "other files stay")
	Installer.undo(root, moved)
	expect(Installer.read(root.path_join("Vagrant.exe")) == "old exe" and Installer.read(root.path_join("Vagrant.pck")) == "old pck" and not FileAccess.file_exists(root.path_join("Licenses/A.txt")), "undo brings the old game back")
	Installer.tidy(root, "9")
	expect(Installer.files(Installer.inside(root, "")).is_empty(), "an installed update leaves nothing behind")
