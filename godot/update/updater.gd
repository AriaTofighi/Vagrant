extends Node

# Looks for a newer release once per launch. Windows downloads it in the
# background and offers a restart. Everything else gets a link to the page.
# Offline play and failed checks stay silent.
const Installer = preload("res://update/installer.gd")
enum Offer { NONE, LINK, RESTART }

signal offered(version: String, restart: bool)

var offer := Offer.NONE
var root := OS.get_executable_path().get_base_dir()
var current := str(ProjectSettings.get_setting("application/config/version"))
# Unpacking waits until this says the player is not in a run.
var idle := func() -> bool: return true

func _ready() -> void:
	if Installer.UPDATED in OS.get_cmdline_user_args():
		# The title is up, so the new version works. The installer waits for this.
		for i in 3:
			await get_tree().process_frame
		Installer.write(Installer.inside(root, "started"), current)
	await get_tree().create_timer(3.0).timeout
	_check()

func _check() -> void:
	var automatic := OS.get_name() == "Windows" and Installer.can_install(root)
	if automatic:
		Installer.tidy(root, current)
	var release := read_feed(await _fetch(ProjectSettings.get_setting("update/feed")),
		ProjectSettings.get_setting("update/public_key"))
	if release.is_empty() or not newer(release.version, current):
		return
	if automatic and Installer.read(Installer.inside(root, "skip")) != release.version:
		if Installer.read(Installer.inside(root, "ready")) == release.version or await _download(release):
			_offer(Offer.RESTART, release.version)
			return
	_offer(Offer.LINK, release.version)

func _offer(kind: Offer, version: String) -> void:
	offer = kind
	offered.emit(version, kind == Offer.RESTART)

# The player chose the offer. Returns true if the game must close now.
func accept() -> bool:
	if offer == Offer.RESTART and Installer.launch(root):
		return true
	OS.shell_open(ProjectSettings.get_setting("update/page"))
	return false

func _fetch(url: String) -> PackedByteArray:
	var request := HTTPRequest.new()
	request.timeout = 15.0
	request.body_size_limit = 65536
	add_child(request)
	var body := PackedByteArray()
	if request.request(url) == OK:
		var reply: Array = await request.request_completed
		if reply[0] == HTTPRequest.RESULT_SUCCESS and reply[1] == 200:
			body = reply[3]
	request.queue_free()
	return body

func _download(release: Dictionary) -> bool:
	var request := HTTPRequest.new()
	request.use_threads = true
	request.download_chunk_size = 262144
	request.download_file = Installer.inside(root, "download.zip")
	request.body_size_limit = int(release.size)
	add_child(request)
	var ok := request.request(release.url) == OK
	if ok:
		var reply: Array = await request.request_completed
		ok = reply[0] == HTTPRequest.RESULT_SUCCESS and reply[1] == 200
	request.queue_free()
	if not ok:
		return false
	while not idle.call():
		await get_tree().create_timer(1.0).timeout
	var result := [false]
	var folder := root
	var task := WorkerThreadPool.add_task(func() -> void:
		result[0] = Installer.stage(folder, release.version, release.sha256))
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	return result[0]

# The feed holds the release details and a signature over them. Without a match
# for the key built into the game, the feed counts as empty.
static func read_feed(body: PackedByteArray, public_key: String) -> Dictionary:
	var json := JSON.new()
	if body.is_empty() or json.parse(body.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	var payload := Marshalls.base64_to_raw(str(json.data.get("payload", "")))
	var signature := Marshalls.base64_to_raw(str(json.data.get("signature", "")))
	var key := CryptoKey.new()
	if payload.is_empty() or signature.is_empty() or key.load_from_string(public_key, true) != OK:
		return {}
	if not Crypto.new().verify(HashingContext.HASH_SHA256, digest(payload), signature, key):
		return {}
	if json.parse(payload.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return {}
	var release: Dictionary = json.data
	return release if release.has_all(["version", "url", "size", "sha256"]) else {}

static func digest(bytes: PackedByteArray) -> PackedByteArray:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish()

static func newer(version: String, than: String) -> bool:
	var a := version.split(".")
	var b := than.split(".")
	for i in maxi(a.size(), b.size()):
		var left := a[i].to_int() if i < a.size() else 0
		var right := b[i].to_int() if i < b.size() else 0
		if left != right:
			return left > right
	return false
