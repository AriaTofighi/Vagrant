extends SceneTree

# The parts of tools/release.py that need Godot.
#   key <private key>                  make the signing key, and print its public half
#   sign <payload> <private key> <out> sign the update feed, then read it back as the game does
#   licenses <folder>                  write the engine's license texts
const Updater = preload("res://update/updater.gd")

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var ok := false
	match args[0]:
		"key": ok = make_key(args[1])
		"sign": ok = sign_feed(args[1], args[2], args[3])
		"licenses": ok = licenses(args[1])
	quit(0 if ok else 1)

func make_key(path: String) -> bool:
	if FileAccess.file_exists(path):
		printerr("A key already exists. Players' games only accept that one.")
		return false
	var key := Crypto.new().generate_rsa(4096)
	if key.save(path) != OK:
		return false
	print(key.save_to_string(true))
	return true

func sign_feed(source: String, private: String, out: String) -> bool:
	var payload := FileAccess.get_file_as_bytes(source)
	var key := CryptoKey.new()
	if key.load(private) != OK:
		return false
	var signature := Crypto.new().sign(HashingContext.HASH_SHA256, Updater.digest(payload), key)
	var feed := JSON.stringify({"payload": Marshalls.raw_to_base64(payload), "signature": Marshalls.raw_to_base64(signature)})
	if Updater.read_feed(feed.to_utf8_buffer(), ProjectSettings.get_setting("update/public_key")).is_empty():
		printerr("This key does not match update/public_key in project.godot.")
		return false
	return FileAccess.open(out, FileAccess.WRITE).store_string(feed)

func licenses(folder: String) -> bool:
	var text := ""
	for part: Dictionary in Engine.get_copyright_info():
		text += "%s\n" % part.name
		for piece: Dictionary in part.parts:
			for holder: String in piece.copyright:
				text += "  Copyright %s\n" % holder
			text += "  License: %s\n" % piece.license
		text += "\n"
	var terms := Engine.get_license_info()
	for title: String in terms:
		text += "%s\n\n%s\n\n" % [title, terms[title]]
	return FileAccess.open(folder.path_join("GODOT-LICENSE.txt"), FileAccess.WRITE).store_string(Engine.get_license_text()) \
		and FileAccess.open(folder.path_join("COPYRIGHT.txt"), FileAccess.WRITE).store_string(text)
