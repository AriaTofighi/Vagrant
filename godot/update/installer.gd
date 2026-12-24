extends RefCounted

# Swaps the files of a Windows build. A running game cannot replace itself, so
# it starts a copy of itself from FOLDER, which waits for the game to close.
# The copy is the version already installed, so a broken release can be undone.
const GAME := "Vagrant.exe"
const PACK := "Vagrant.pck"
const FOLDER := "update-files"
const INSTALL := "--install-update"
const UPDATED := "--updated"
const CLOSE_WAIT := 30000
const START_WAIT := 120000

static func inside(root: String, name: String) -> String:
	return root.path_join(FOLDER).path_join(name)

# Whether this folder holds a game that may be replaced.
static func can_install(root: String) -> bool:
	if not FileAccess.file_exists(root.path_join(GAME)) or not FileAccess.file_exists(root.path_join(PACK)):
		return false
	if DirAccess.make_dir_recursive_absolute(root.path_join(FOLDER)) != OK:
		return false
	return write(inside(root, "probe"), "") and DirAccess.remove_absolute(inside(root, "probe")) == OK

static func write(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	return file != null and file.store_string(text)

static func read(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""

static func remove_tree(folder: String) -> void:
	var dir := DirAccess.open(folder)
	if dir == null:
		return
	dir.include_hidden = true
	for name in dir.get_files():
		dir.remove(name)
	for name in dir.get_directories():
		if not dir.is_link(name):
			remove_tree(folder.path_join(name))
		dir.remove(name)
	DirAccess.remove_absolute(folder)

static func files(folder: String, prefix := "") -> PackedStringArray:
	var found := PackedStringArray()
	var dir := DirAccess.open(folder)
	if dir == null:
		return found
	dir.include_hidden = true
	for name in dir.get_files():
		found.append(prefix + name)
	for name in dir.get_directories():
		found.append_array(files(folder.path_join(name), prefix + name + "/"))
	return found

# Clear what earlier updates left. A finished download that waits stays.
static func tidy(root: String, current: String) -> void:
	for name in ["helper", "old"]:
		remove_tree(inside(root, name))
	for name in ["download.zip", "started"]:
		if FileAccess.file_exists(inside(root, name)):
			DirAccess.remove_absolute(inside(root, name))
	if read(inside(root, "ready")) in ["", current]:
		discard(root)

static func discard(root: String) -> void:
	if FileAccess.file_exists(inside(root, "ready")):
		DirAccess.remove_absolute(inside(root, "ready"))
	remove_tree(inside(root, "new"))

# Check the download and unpack it. "ready" comes last, so a copy cut short
# is never installed.
static func stage(root: String, version: String, digest: String) -> bool:
	var archive := inside(root, "download.zip")
	discard(root)
	var ok := FileAccess.get_sha256(archive) == digest and _unpack(archive, inside(root, "new"))
	DirAccess.remove_absolute(archive)
	if not ok or not write(inside(root, "ready"), version):
		discard(root)
		return false
	return true

static func _unpack(archive: String, folder: String) -> bool:
	var zip := ZIPReader.new()
	if zip.open(archive) != OK:
		return false
	var names := zip.get_files()
	var ok := GAME in names and PACK in names
	for name in names:
		if not ok:
			break
		if name.ends_with("/"):
			continue
		if name.is_absolute_path() or ":" in name or "\\" in name or ".." in name.split("/") or name.begins_with(FOLDER):
			ok = false
			break
		var path := folder.path_join(name)
		ok = DirAccess.make_dir_recursive_absolute(path.get_base_dir()) == OK
		var file := FileAccess.open(path, FileAccess.WRITE) if ok else null
		ok = file != null and file.store_buffer(zip.read_file(name))
	zip.close()
	return ok

# Start the copy that installs the update. The game must close right after.
static func launch(root: String) -> bool:
	var helper := inside(root, "helper")
	remove_tree(helper)
	if DirAccess.make_dir_recursive_absolute(helper) != OK:
		return false
	for name in DirAccess.get_files_at(root):
		if name in [GAME, PACK] or name.get_extension() == "dll":
			if DirAccess.copy_absolute(root.path_join(name), helper.path_join(name)) != OK:
				return false
	return OS.create_process(helper.path_join(GAME), ["--headless", "--", INSTALL]) > 0

# The copy's whole job.
static func install() -> void:
	var root := OS.get_executable_path().get_base_dir().get_base_dir().get_base_dir()
	var game := root.path_join(GAME)
	if OS.get_executable_path().get_base_dir() != inside(root, "helper") or not FileAccess.file_exists(game):
		return
	var moved := PackedStringArray()
	if _closed(game):
		moved = swap(root)
		if moved.is_empty():
			_give_up(root)
	if moved.is_empty():
		OS.create_process(game, [])
		return
	var started := inside(root, "started")
	if FileAccess.file_exists(started):
		DirAccess.remove_absolute(started)
	var id := OS.create_process(game, ["--", UPDATED])
	var deadline := Time.get_ticks_msec() + START_WAIT
	while Time.get_ticks_msec() < deadline:
		var running := id > 0 and OS.is_process_running(id)
		if FileAccess.file_exists(started):
			discard(root)
			remove_tree(inside(root, "old"))
			return
		if not running:
			undo(root, moved)
			_give_up(root)
			OS.create_process(game, [])
			return
		OS.delay_msec(100)

# This version gets a link from now on. The next one can try again.
static func _give_up(root: String) -> void:
	write(inside(root, "skip"), read(inside(root, "ready")))
	discard(root)

# Windows refuses to open a program for writing while it runs.
static func _closed(game: String) -> bool:
	var deadline := Time.get_ticks_msec() + CLOSE_WAIT
	while Time.get_ticks_msec() < deadline:
		if FileAccess.open(game, FileAccess.READ_WRITE) != null:
			return true
		OS.delay_msec(100)
	return false

# Returns the files it replaced, or none if it had to put them back.
static func swap(root: String) -> PackedStringArray:
	var moved := PackedStringArray()
	remove_tree(inside(root, "old"))
	for name in files(inside(root, "new")):
		var target := root.path_join(name)
		if FileAccess.file_exists(target) and not _move(target, inside(root, "old").path_join(name)):
			undo(root, moved)
			return PackedStringArray()
		moved.append(name)
		if not _move(inside(root, "new").path_join(name), target):
			undo(root, moved)
			return PackedStringArray()
	return moved

static func undo(root: String, moved: PackedStringArray) -> void:
	for name in moved:
		var target := root.path_join(name)
		var before := inside(root, "old").path_join(name)
		if FileAccess.file_exists(target):
			_move(target, inside(root, "new").path_join(name))
		if FileAccess.file_exists(before):
			_move(before, target)

# Virus scanners can hold a new file for a moment.
static func _move(from: String, to: String) -> bool:
	DirAccess.make_dir_recursive_absolute(to.get_base_dir())
	for attempt in 20:
		if DirAccess.rename_absolute(from, to) == OK:
			return true
		OS.delay_msec(100)
	return false
