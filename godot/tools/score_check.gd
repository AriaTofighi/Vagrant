extends SceneTree

# Headless checks for the layered score and the two small machines' models.
const Sound = preload("res://combat/sound.gd")
const EnemyRig = preload("res://art/enemy_rig.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("begin")

func expect(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("  FAIL: ", label)

func settle(sound: Sound, seconds: float) -> void:
	for i in roundi(seconds * 60):
		sound.blend_score(1.0 / 60.0)

func begin() -> void:
	score()
	models()
	print("SCORE_CHECK ", "PASS" if failures == 0 else "FAIL")
	await process_frame
	quit(1 if failures else 0)

func score() -> void:
	var sound := Sound.new()
	root.add_child(sound)
	sound.set_process(false)
	sound.start_background()
	expect(sound.music.playing, "the score plays")
	var length := sound._score.get_sync_stream(0).get_length()
	for i in Sound.LAYERS.size():
		expect(absf(sound._score.get_sync_stream(i + 1).get_length() - length) < 0.002, Sound.LAYERS[i] + " is as long as the main loop")
	settle(sound, 5.0)
	expect(sound.layer_db(0) == -80.0 and sound.layer_db(1) == -80.0, "standing still is calm")
	sound._speed = 34.0
	settle(sound, 5.0)
	expect(sound.layers[0] > 0.9 and sound.layers[1] < 0.01, "speed brings in its own layer")
	sound.danger = 1.0
	settle(sound, 5.0)
	expect(sound.layers[1] > 0.9, "and so does danger")
	var loud := sound.layer_db(1)
	sound.spatial("lock", Vector3.ZERO, -10.0)
	expect(sound.layer_db(0) < sound.LAYER_DB[0] - 10.0 and sound.layer_db(1) < loud - 10.0, "both make room for an attack warning")
	sound._process(1.0)
	expect(sound.layer_db(1) > loud - 1.0, "then come back")
	sound.rest()
	settle(sound, 12.0)
	expect(sound.layers.max() < 0.05, "a choice settles the music")
	# The Landlord's voice follows the line and frays as the run goes on.
	sound.speak("Do you have a receipt for that? I do.", 1)
	var calm := sound.syllables.duplicate()
	expect(calm.count(0.0) == 2 and calm.size() > 9 and calm.size() < 16, "one syllable for each in the line (%d)" % calm.size())
	sound._talk(0.01)
	expect(sound.speech.playing and sound.syllables.size() == calm.size() - 1, "spoken in turn")
	for i in 600:
		sound._talk(1.0 / 60.0)
	expect(sound.syllables.is_empty(), "and then it stops")
	sound.speak("Do you have a receipt for that? I do.", 5)
	expect(sound.syllables.max() > calm.max() and sound._pace > 1.3, "faster and higher near the end")
	sound.clear()
	expect(sound.syllables.is_empty(), "leaving cuts them off")
	sound.music.stop()
	sound.queue_free()

func models() -> void:
	for item: Array in [["Skitterer", EnemyRig.SKITTERER, ["LegFL", "LegBL", "LegFR", "LegBR"], Vector3(2.3, 1.2, 2.0)],
			["Weaver", EnemyRig.WEAVER, [], Vector3(2.9, 2.9, 1.0)]]:
		var parent := Node3D.new()
		root.add_child(parent)
		var rig := EnemyRig.new(item[1], parent)
		expect(rig.armor != null and rig.core != null and rig.edges.size() == 1, item[0] + " has armor, a core and an edge")
		for bone: String in item[2]:
			expect(rig.bone(bone) >= 0, "%s has %s" % [item[0], bone])
		var box := rig.armor.mesh.get_aabb()
		expect(box.size.x < item[3].x and box.size.y < item[3].y and box.size.z < item[3].z and box.size.x > item[3].x * 0.7,
			"%s is the size of its hit boxes %s" % [item[0], box])
		var triangles := 0
		for part: MeshInstance3D in [rig.armor, rig.core, rig.edges[0]]:
			triangles += part.mesh.get_faces().size() / 3
		print("  %s: %s, %d triangles, %d surfaces" % [item[0], box, triangles, rig.armor.mesh.get_surface_count()])
		expect(triangles < 5000, item[0] + " is light enough for a crowd")
		parent.queue_free()
