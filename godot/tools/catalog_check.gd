extends SceneTree

# Headless check of the enemy catalog. Every enemy script is listed, waves and
# squads only use listed IDs, and every enemy spawns and runs in both arenas.
const Practice = preload("res://practice.gd")
const Pause = preload("res://ui/pause.gd")
const Catalog = Practice.Catalog
const Squads = Practice.Squads
const Landlord = preload("res://run/landlord.gd")
const Enemy = preload("res://combat/enemy.gd")
const Command = preload("res://player/command.gd")
const FOLDER := "res://combat/enemies/"
const FIELDS := ["script", "drop_time", "flying", "heavy", "agent", "arena_hp", "hunt_hp", "title"]
const DT := 1.0 / 120.0
var game: Practice
var failed := false

func _initialize() -> void:
	Engine.physics_ticks_per_second = 120
	call_deferred("begin")

func check(ok: bool, label: String) -> void:
	if not ok:
		print("FAIL ", label)
		failed = true

func begin() -> void:
	check_lists()
	game = Practice.new()
	game.automated = true
	game.load_saved_settings = false
	root.add_child(game)
	game.set_physics_process(false)
	game.set_process_input(false)
	await physics_frame
	for id: String in Catalog.ENEMIES:
		var enemy := Catalog.create(id)
		var at := Vector3(0, 16 if enemy.flying else .02, -100)
		game.add_enemy(enemy, game.course.combat_offset + at,
			game.course.combat_arena_bounds(), game.course.chase_obstacles)
		await watch(enemy, id + " in Free Practice", game.course.combat_offset + Vector3(0, .02, -80))
	game.menu.select_mode(Pause.PracticeMode.ARENA)
	game.reset()
	# Skip the upgrade choice and keep the waves out of the way.
	game.run.state = game.run.State.FIGHTING
	game.wave_spawner.stop()
	for id: String in Catalog.ENEMIES:
		var enemy := game._spawn_wave_enemy(id, Vector3(0, 14 if Catalog.is_flying(id) else .02, -8))
		if Catalog.arena_hp(id) > 0:
			check(enemy.maximum == Catalog.arena_hp(id), id + " uses its Wave Arena health")
		await watch(enemy, id + " in Wave Arena", Vector3(0, .02, 14))
	# Reattach the Free Practice map so it is freed on exit.
	game.menu.select_mode(Pause.PracticeMode.FREE)
	game.reset()
	await physics_frame
	print("FAIL" if failed else "PASS", " catalog_check (%d enemies)" % Catalog.ENEMIES.size())
	game.fx.audio.clear()
	OS.delay_msec(120)
	quit(1 if failed else 0)

func check_lists() -> void:
	var listed := []
	for id: String in Catalog.ENEMIES:
		var entry: Dictionary = Catalog.ENEMIES[id]
		listed.append(entry.script.resource_path)
		check(Catalog.drop_time(id) > 0.0, id + " has a drop time")
		check(Landlord.KILLED_BY.has(id), id + " has a Landlord line in KILLED_BY")
		if Catalog.is_agent(id):
			check(entry.has("title") and Catalog.hunt_hp(id) > 0, id + " has a name and hunt health")
		for field: String in entry:
			check(FIELDS.has(field), "%s: unknown field %s" % [id, field])
	for file in ResourceLoader.list_directory(FOLDER):
		if file.ends_with(".gd"):
			check(listed.count(FOLDER + file) == 1, file + " is listed once")
	for from: int in Landlord.LATER:
		for moment: String in Landlord.LATER[from]:
			check(Landlord.LINES.has(moment), "the Landlord has an early line for " + moment)
	for space in range(2, Practice.SPACES.size() + 1):
		check(Landlord.LINES.has("enter%d" % space), "the Landlord greets Space %d" % space)
	for wave: Dictionary in Practice.WaveSpawner.WAVES:
		for id: String in wave.roster:
			check(Catalog.ENEMIES.has(id), "%s: unknown enemy %s" % [wave.name, id])
	check(Squads.SQUADS.size() == Squads.Squad.size(), "every squad has a name in the enum")
	for squad: Dictionary in Squads.SQUADS:
		for member: Array in squad.members:
			check(Catalog.ENEMIES.has(member[0]), "%s: unknown enemy %s" % [squad.name, member[0]])

# Stay near the player until it attacks, for at most four seconds.
func watch(enemy: Enemy, label: String, at: Vector3) -> void:
	check(enemy.hp > 0 and enemy.hp == enemy.maximum, label + " starts at full health")
	check(game.enemies == [enemy], label + " joins the fight")
	var attacked := false
	for i in 480:
		if i % 60 == 0:
			game.player.position = at
			game.player.velocity = Vector3.ZERO
		game.player.health = 100
		game.step_local(Command.new(), DT)
		attacked = attacked or enemy.threat_urgent
		await physics_frame
		if attacked and i >= 60:
			break
	check(attacked, label + " attacks")
	check(not (enemy.flying and enemy.is_on_floor()), label + " stays in the air")
	game.remove_enemy(enemy)
	game.projectiles.clear()
	game.hazards.clear()
	game.director.reset()
