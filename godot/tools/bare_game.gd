extends "res://practice.gd"

# The same game with nothing to see or hear, so a pilot can train faster. Only
# leave out what no rule, aim or pilot can notice. To check that a fight still
# plays out the same, run: python tools/pilot_train.py check

class Silence extends "res://combat/sound.gd":
	func _ready() -> void:
		pass
	func _process(_dt: float) -> void:
		pass
	func start_background() -> void:
		pass
	func speak(_line: String, _mood := 1) -> void:
		pass
	func hush() -> void:
		pass
	func play(_id: String, _db := -15.0, _bus: StringName = &"Movement", _pitch := 1.0) -> void:
		pass
	func play_arrival(_id: String) -> void:
		pass
	func skip_arrival() -> void:
		pass
	func spatial(_id: String, _point: Vector3, _db: float, _bus: StringName = &"Enemies", _pitch := 1.0) -> void:
		pass
	func stop_warnings() -> void:
		pass
	func crossfire(_point: Vector3) -> void:
		pass
	func confirm(_weak: bool, _lethal: bool) -> void:
		pass
	func launch(_blaster: bool, _empty: bool) -> void:
		pass
	func fire(_shotgun: bool, _empty: bool) -> void:
		pass
	func surface(_point: Vector3, _grazing: bool) -> void:
		pass
	func motion(_speed: float, _taut: bool, _thrust: float, _pump: float, _diving: bool, _sliding: bool, _dt: float, _hover_thrust := 0.0) -> void:
		pass
	func rest() -> void:
		pass
	func clear() -> void:
		pass

class NoDust extends "res://art/ground_dust.gd":
	func _ready() -> void:
		pass
	func clear() -> void:
		pass
	func contact(_body: CharacterBody3D, _sole: Vector3, _sliding: bool, _step: bool, _dt: float) -> void:
		pass
	func scuff(_at: Vector3, _normal: Vector3, _travel: Vector3, _count: int) -> void:
		pass
	func dive_slide(_body: CharacterBody3D, _strength: float) -> void:
		pass
	func scrape(_sole: Vector3, _normal: Vector3, _descent: float) -> void:
		pass
	func tick(_dt: float) -> void:
		pass

# A machine breaking up shakes the camera, which changes what a pilot can see.
# So this keeps the time and place of every break and none of the pieces.
class Breaks extends "res://combat/wreckage.gd":
	func _ready() -> void:
		pass
	func wreck(shell: Node3D, height: float, push: Vector3, grade: Grade) -> void:
		var center := shell.global_position + Vector3.UP * height * 0.4
		if grade == Grade.LIGHT:
			broke.emit(grade, center)
			return
		var husk := Husk.new()
		husk.center = center
		husk.grade = grade
		husk.life = HOLD[grade]
		if grade == Grade.HEAVY:
			husk.wait = HANG
			husk.velocity = push * 0.75 + Vector3.UP * 7.5
		_husks.append(husk)
	func scatter(_at: Vector3, _height: float, _push := Vector3.ZERO) -> void:
		pass
	func tick(dt: float) -> void:
		for i in range(_husks.size() - 1, -1, -1):
			var husk := _husks[i]
			if husk.wait > 0.0:
				husk.wait -= dt
				continue
			husk.life -= dt
			if husk.grade == Grade.HEAVY:
				husk.velocity.y -= GRAVITY * dt
				husk.center += husk.velocity * dt
			if husk.life <= 0.0:
				_husks.remove_at(i)
				broke.emit(husk.grade, husk.center)
	func clear() -> void:
		_husks.clear()

class NoEffects extends "res://combat/effects.gd":
	func _init() -> void:
		audio.free()
		dust.free()
		wreckage.free()
		audio = Silence.new()
		dust = NoDust.new()
		wreckage = Breaks.new()
	func _ready() -> void:
		add_child(audio)
		add_child(dust)
		add_child(wreckage)
	func burst(_at: Vector3, _normal: Vector3, _color: Color, _count: int, _sparks := false) -> void:
		pass
	func tick(dt: float) -> void:
		wreckage.tick(dt)
	func clear() -> void:
		wreckage.clear()

func _init() -> void:
	for part: Node in [fx.audio, fx.dust, fx.wreckage, fx]:
		part.free()
	fx = NoEffects.new()

func _ready() -> void:
	super()
	# It only holds a pose for the eye.
	menu.hit_pause = false
	hud.process_mode = Node.PROCESS_MODE_DISABLED
	hud.hide()

# Shots are traced from the eye, and darts and orbs start there too. The body
# only has to be in the right place.
func pose_local(_dt: float, _firing: bool) -> void:
	model.position = player.position
	model.rotation.y = cam.yaw
