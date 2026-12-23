extends Control

const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
const Enemy = preload("res://combat/enemy.gd")
const Catalog = preload("res://combat/enemy_catalog.gd")
const Weapon = preload("res://combat/weapon.gd")
const Outlines = preload("res://ui/gun_outlines.gd")
const Rounds = preload("res://combat/rounds.gd")
const Symbol = preload("res://ui/upgrade_symbol.gd")
const AgentSymbol = preload("res://ui/agent_symbol.gd")
const Hunt = preload("res://combat/hunt.gd")
const Controls = preload("res://player/controls.gd")
const Motion = preload("res://tuning/motion.gd")
const DISPLAY = preload("res://art/fonts/BarlowSemiCondensed-ExtraBoldItalic.ttf")
const SHADOW := Color(0, 0, 0, .94)
const MUTED := Color("bdc3cc")
const TRACK := Color(.05, .07, .12, .55)
# White is information, gold is yours to use, coral is a threat.
const DANGER := Color("ff6f5e")
const GUTTER := 40.0
const WIDTH := 240.0
const RADAR_RANGE := 60.0
const RADAR_HEIGHT := 4.0
const RADAR_RADIUS := 84.0
# Leave space above the dial for the pilot replay controls.
const RADAR_TOP := 90.0
# The wave banner and starting count use larger type.
const VALUE := 44
const TITLE := 24
const LABEL := 18
const BANNER := 54
# Bars lean with the italic type.
const SLANT := .24
const LOW_HEALTH := 30
const BANNER_SECONDS := 3.0
const TECH_SECONDS := 1.5
const Trial = preload("res://traversal_trial.gd")
var _display := FontVariation.new()
var _unit := 1.0
var _recent_hp := 0.0
var trial: Trial
var wave_spawner: Node = null
var run = null
var show_speed := false
var peak_speed := 0.0
var combat_active := false
var _chain := 0
var player: Walker
var enemies: Array[Enemy] = []
var camera: Camera3D
var weapon: Weapon
var rounds: Rounds
var controls: Controls
var motion: Motion
var invulnerable := false
var diagnostics := false
var hurt := 0.0
var frame_ms := 0.0
var _last_tech := ""
var _tech_speed := ""
var _tech_left := 0.0
var _hover_flash := 0.0
var _hover_flash_from := 0.0
var _hover_gauge_alpha := 0.0
var _boss_trail := 0.0
var _wave_shown := 0
var _banner := ""
var _banner_title := ""
var _banner_left := 0.0
var _banner_tint := Kit.WHITE
# How long the player was last spotted for, so the bar always starts full.
var _spot_full := 1.0

func _ready() -> void:
	# Tabular digits keep the clock and counters steady as values change.
	var tabular := TextServerManager.get_primary_interface().name_to_tag("tnum")
	_display.base_font = DISPLAY
	_display.opentype_features = {tabular: 1}
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(delta: float) -> void:
	frame_ms = lerpf(frame_ms, delta * 1000, 0.1)
	if player and is_visible_in_tree():
		if hurt <= 0.0:
			_recent_hp -= delta * 75.0
		_recent_hp = maxf(player.health, _recent_hp)
		if run and is_instance_valid(run.boss):
			_boss_trail = maxf(run.boss.hp, _boss_trail - delta * run.boss.maximum * .18)
	queue_redraw()

func clear_tech() -> void:
	_recent_hp = 0.0
	_chain = 0
	_last_tech = ""
	_tech_speed = ""
	_tech_left = 0.0
	_hover_flash = 0.0
	_hover_flash_from = 0.0
	_hover_gauge_alpha = 0.0
	_boss_trail = 0.0
	_wave_shown = 0
	_banner_left = 0.0

# Name each wave as it starts and mark the moment it ends.
func track_wave(dt: float) -> void:
	_banner_left = maxf(0.0, _banner_left - dt)
	_spot_full = maxf(player.spotted, _spot_full if player.spotted > 0.0 else 0.01)
	if run:
		_track_hunt()

# A Space opens with its name. After that each wave and the Agent get a line.
func _track_hunt() -> void:
	if wave_spawner.preparation_left > 0.0:
		return
	var agent: bool = not wave_spawner.agents.is_empty()
	var mark: int = run.space * 16 + wave_spawner.stage * 2 + int(agent)
	if wave_spawner.beat == Hunt.Beat.REST or mark == _wave_shown:
		return
	var entered: bool = _wave_shown == 0 or _wave_shown / 16 != run.space
	_wave_shown = mark
	_banner = ""
	_banner_tint = Kit.WHITE
	if agent:
		_banner_title = Catalog.title(wave_spawner.agents[0].archetype)
		_banner_tint = DANGER
	elif wave_spawner.stage > wave_spawner.WAVE_COUNT:
		_wave_shown = 0
		return
	else:
		_banner_title = "Wave %d" % wave_spawner.stage
		if entered:
			_banner = wave_spawner.theme
	_banner_left = BANNER_SECONDS

# Latch the event on the physics tick. A render frame can span several ticks.
func track_tech(before: float, dt: float) -> void:
	if wave_spawner:
		track_wave(dt)
	peak_speed = maxf(peak_speed, player.velocity.slide(Vector3.UP).length())
	_tech_left = maxf(0.0, _tech_left - dt)
	var previous := _last_tech
	if player.skim_gain > 0.0:
		_last_tech = "WALL SKIM"
	elif player.hook.struck:
		_last_tech = "GRAPPLE STRIKE"
	elif player.hook.timed_release:
		_last_tech = "SLINGSHOT"
	elif player.slide_gain > 0.0:
		_last_tech = "DIVE SLIDE"
	else:
		return
	if _tech_left == 0.0:
		_chain = 1
	elif previous != _last_tech:
		_chain += 1
	var after := player.velocity.slide(Vector3.UP).length()
	_tech_speed = "%.1f to %.1f m/s" % [before, after]
	_tech_left = TECH_SECONDS

func track_hover(dt: float) -> void:
	_hover_flash = maxf(0.0, _hover_flash - dt)
	if player.hover_gain > 0.0001:
		var base := maxf(0.0, player.hover_charge - player.hover_gain)
		_hover_flash_from = minf(_hover_flash_from, base) if _hover_flash > 0.0 else base
		_hover_flash = 0.38
	# A full charge needs no gauge, so this is the only hover readout.
	var show_gauge := not player.hover_unlimited and (player.hovering or player.hover_charge < 0.995 or _hover_flash > 0.0)
	_hover_gauge_alpha = move_toward(_hover_gauge_alpha, 1.0 if show_gauge else 0.0, dt * (10.0 if show_gauge else 4.0))

func draw_tech(bottom: float) -> void:
	var alpha := smoothstep(0.0, .24, _tech_left)
	var baseline := bottom - 74
	words(Vector2(GUTTER, baseline), _last_tech, TITLE, Color(Kit.GOLD, alpha))
	var links: int = run.chain if run else _chain
	if links > 1:
		words(Vector2(GUTTER + label_width(_last_tech, TITLE) + 12, baseline), "×%d" % links, TITLE, Color(Kit.WHITE, alpha))
	if show_speed:
		words(Vector2(GUTTER, baseline - 28), _tech_speed, LABEL, Color(MUTED, alpha))

# Convert layout units before rasterization. Scaling a cached glyph texture
# with the canvas transform makes the strokes soft at fractional scales.
func font_pixels(points: int) -> int:
	return maxi(14, roundi(points * _unit))

func label_width(title: String, points: int) -> float:
	return _display.get_string_size(title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, font_pixels(points)).x / _unit

func words(at: Vector2, title: String, points: int, color := Kit.WHITE, align := HORIZONTAL_ALIGNMENT_LEFT, caps := true) -> void:
	viewport_text(at * _unit, title, points, color, align, caps)

func viewport_text(at: Vector2, title: String, points: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT, caps := true) -> void:
	var pixels := font_pixels(points)
	if caps:
		title = title.to_upper()
	if align != HORIZONTAL_ALIGNMENT_LEFT:
		var width := _display.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels).x
		at.x -= width if align == HORIZONTAL_ALIGNMENT_RIGHT else width * .5
	at = at.round()
	# Drop small shadows straight down so they leave the letter spacing clear.
	var drift := smoothstep(20.0, 34.0, points)
	var offset := Vector2(pixels * .035 * drift, maxf(1.6 * _unit, pixels * .055)).round()
	draw_string(_display, at + offset, title, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(SHADOW, .78 * color.a))
	draw_string(_display, at, title, HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, color)

func warning_text(at: Vector2, title: String, color := DANGER) -> void:
	var w := label_width(title, 20) * _unit
	at.x = clampf(at.x, w / 2 + 16, size.x - w / 2 - 16)
	viewport_text(at, title, 20, color, HORIZONTAL_ALIGNMENT_CENTER)

func stroke(a: Vector2, b: Vector2, color: Color, width := 2.0) -> void:
	draw_line(a, b, SHADOW, width + 2.5, true)
	draw_line(a, b, color, width, true)

func clock(seconds: float) -> String:
	# Round once so a time just below a minute cannot display as 00:60.00.
	var hundredths := roundi(seconds * 100.0)
	return "%02d:%02d.%02d" % [floori(hundredths / 6000.0), floori(hundredths / 100.0) % 60, hundredths % 100]

func slab(rect: Rect2, tint: Color) -> void:
	if rect.size.x < 1.0 or tint.a <= 0.0:
		return
	var lean := minf(rect.size.y * SLANT, rect.size.x)
	var a := rect.position + Vector2(lean, 0)
	var b := Vector2(rect.end.x + lean, rect.position.y)
	var c := rect.end
	var d := Vector2(rect.position.x, rect.end.y)
	draw_colored_polygon(PackedVector2Array([a, b, c, d]), tint)

# Every bar in the HUD. The trail shows what was just lost.
func meter(rect: Rect2, fraction: float, tint: Color, alpha := 1.0, trail := 0.0) -> void:
	rect = Rect2(rect.position.round(), rect.size.round())
	fraction = clampf(fraction, 0.0, 1.0)
	slab(rect, Color(TRACK, TRACK.a * alpha))
	if trail > fraction:
		slab(Rect2(rect.position, Vector2(rect.size.x * minf(trail, 1.0), rect.size.y)), Color(DANGER, .8 * alpha))
	slab(Rect2(rect.position, Vector2(rect.size.x * fraction, rect.size.y)), Color(tint, alpha))

# A key and what it does, for a move the player has not made yet.
func draw_lesson(area: Vector2) -> void:
	var lessons = run.game.lessons
	if lessons.now.is_empty():
		return
	var key: String = run.game.controls.label(lessons.now[1])
	var word: String = lessons.now[2]
	var alpha: float = smoothstep(0.0, 1.0, lessons.done if lessons.done > 0.0 else lessons.shown)
	var tint := Kit.GOLD if lessons.done > 0.0 else Kit.WHITE
	const PAD := 13.0
	const HIGH := 34.0
	var cap := maxf(HIGH, label_width(key, 18) + PAD * 2.0)
	var wide := cap + 12.0 + label_width(word, 22)
	var at := Vector2((area.x - wide) * .5, area.y - 176.0)
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(Kit.INK, .72 * alpha)
	plate.set_corner_radius_all(roundi(9.0 * _unit))
	draw_style_box(plate, Rect2(((at - Vector2(8, 8)) * _unit).round(), (Vector2(wide + 24.0, HIGH + 16.0) * _unit).round()))
	var box := StyleBoxFlat.new()
	box.bg_color = Color(tint, .94 * alpha)
	box.set_corner_radius_all(roundi(6.0 * _unit))
	box.border_color = Color(tint.darkened(.38), alpha)
	box.border_width_bottom = maxi(2, roundi(4.0 * _unit))
	draw_style_box(box, Rect2((at * _unit).round(), (Vector2(cap, HIGH) * _unit).round()))
	var pixels := font_pixels(18)
	var shape := _display.get_string_size(key.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, pixels)
	draw_string(_display, ((at + Vector2(cap * .5, HIGH * .5 + 4.5)) * _unit - Vector2(shape.x * .5, 0)).round(), key.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, pixels, Color(Kit.INK, alpha))
	words(at + Vector2(cap + 12.0, HIGH * .5 + 7.0), word, 22, Color(tint, alpha))

func draw_vitals(bottom: float) -> void:
	var low := player.health <= LOW_HEALTH and not invulnerable
	var tint := DANGER if low else Kit.WHITE
	var hp := "∞" if invulnerable else str(player.health)
	words(Vector2(GUTTER, bottom - 22), hp, VALUE, tint)
	var most := float(player.max_health)
	var bar := Rect2(Vector2(GUTTER, bottom - 10) * _unit, Vector2(WIDTH, 10) * _unit)
	meter(bar, 1.0 if invulnerable else player.health / most, tint, 1.0, 0.0 if invulnerable else _recent_hp / most)
	if player.shield > 0:
		words(Vector2(GUTTER + label_width(hp, VALUE) + 12, bottom - 23), "+%d" % player.shield, TITLE, Kit.GOLD)
		slab(Rect2(bar.position - Vector2(-.6, 5) * _unit, Vector2(bar.size.x * player.shield / most, 3 * _unit)), Kit.GOLD)
	if run and run.momentum.healed_left > 0.0:
		var after := label_width(hp, VALUE) + 12
		if player.shield > 0:
			after += label_width("+%d" % player.shield, TITLE) + 12
		words(Vector2(GUTTER + after, bottom - 23), "+%d" % run.momentum.healed, TITLE,
			Color(Kit.WHITE, smoothstep(0.0, .3, run.momentum.healed_left)))
	draw_dashes(Vector2(GUTTER + WIDTH, bottom - 31))
	if combat_active:
		draw_strike(Vector2(GUTTER + WIDTH + 28, bottom - 31))

# Momentum sits between health and ammunition. The number is its damage bonus.
func draw_momentum(middle: float, bottom: float) -> void:
	var bonus := roundi(run.momentum.damage_bonus() * 100.0)
	if bonus <= 0:
		return
	words(Vector2(middle - WIDTH * .5, bottom - 18), "Momentum", LABEL, Kit.WHITE)
	words(Vector2(middle + WIDTH * .5, bottom - 18), "+%d%%" % bonus, TITLE, Kit.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	meter(Rect2(Vector2(middle - WIDTH * .5, bottom - 10) * _unit, Vector2(WIDTH, 10) * _unit), run.momentum.value, Kit.GOLD)

# The bracket from around a machine. Gold while a grapple strike is ready.
func draw_strike(at: Vector2) -> void:
	var ready := player.hook.strike_ready
	bracket((at * _unit).round(), 14.0, Kit.GOLD if ready else Color(MUTED, .55))
	if ready:
		draw_circle((at * _unit).round(), 6.5 * _unit, SHADOW)
		draw_circle((at * _unit).round(), 5.0 * _unit, Kit.GOLD)

func bracket(at: Vector2, extent: float, tint: Color) -> void:
	for i in 4:
		var out := Vector2.ONE.rotated(i * PI / 2) * extent * _unit
		stroke(at + out, at + out - Vector2(out.x * .5, 0), tint, 2.0)
		stroke(at + out, at + out - Vector2(0, out.y * .5), tint, 2.0)

# One arrow per dash you can use now. A spent dash leaves its outline.
func draw_dashes(at: Vector2) -> void:
	var grounded := player.is_on_floor()
	if grounded and player.ground_dash_cooldown <= 0.0:
		return
	var ready := 0 if grounded or not player.dash_ready else 1 + player.spare_dashes
	for i in maxi(1, 1 + player.extra_dashes):
		var tip := ((at - Vector2(i * 16, 0)) * _unit).round()
		var arrow := PackedVector2Array([tip + Vector2(-9, -8) * _unit, tip, tip + Vector2(-9, 8) * _unit])
		draw_polyline(arrow, Color(SHADOW, .6), 7 * _unit, true)
		draw_polyline(arrow, Kit.GOLD if i < ready else Color(MUTED, .55), 3.5 * _unit, true)

func draw_hover_meter(rect: Rect2, alpha: float) -> void:
	var charge := clampf(player.hover_charge, 0.0, 1.0)
	var available := player.hovering or charge >= motion.hover_min_start
	meter(rect, charge, Kit.GOLD if available else MUTED, alpha)
	if _hover_flash > 0.0 and charge > _hover_flash_from:
		slab(Rect2(rect.position + Vector2(rect.size.x * _hover_flash_from, 0), Vector2(rect.size.x * (charge - _hover_flash_from), rect.size.y)),
			Color(Kit.WHITE, smoothstep(0.0, .38, _hover_flash) * alpha))

func draw_weapon_icon(origin: Vector2, kind: Weapon.Kind) -> void:
	var transform_px := Transform2D(0.0, Vector2.ONE * _unit, 0.0, (origin * _unit).round())
	var offset := (Vector2(2, 3) * _unit).round()
	draw_weapon_shape(transform_px.translated(offset), kind, Color(SHADOW, .64))
	draw_weapon_shape(transform_px, kind, Kit.WHITE)

func draw_weapon_shape(transform_px: Transform2D, kind: Weapon.Kind, tint: Color) -> void:
	if kind == Weapon.Kind.SHOTGUN:
		var lever := transform_px * Outlines.lever
		draw_polyline(lever, tint, 3 * _unit, true)
	var profile := transform_px * Outlines.of(kind)
	draw_colored_polygon(profile, tint)

func draw_equipment(right: float, bottom: float) -> void:
	var shotgun := weapon.kind == Weapon.Kind.SHOTGUN
	var low := not weapon.unlimited and weapon.ammo * 4 <= weapon.capacity
	var loaded: bool = run != null and run.rounds_left > 0.0
	var tint := Kit.GOLD if loaded else (DANGER if low else Kit.WHITE)
	var edge := right
	if not weapon.unlimited:
		var capacity := "/ %d" % weapon.capacity
		words(Vector2(right, bottom - 23), capacity, LABEL, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
		edge -= label_width(capacity, LABEL) + 8
	var rounds := "∞" if weapon.unlimited else str(weapon.ammo)
	words(Vector2(edge, bottom - 22), rounds, VALUE, tint, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_weapon_icon(Vector2(right - WIDTH, bottom - 53), weapon.kind)

	# The strip appears only while the gun is busy, on the same line as health.
	var progress := -1.0
	if weapon.switching:
		progress = 1.0 - weapon.switch_left / Weapon.SWITCH_TIME
	elif weapon.reloading:
		progress = weapon.reload_progress
	elif shotgun and weapon.cooldown > 0.0:
		progress = weapon.lever_progress
	elif weapon.kind == Weapon.Kind.BLASTER and weapon.cooldown > 0.0:
		progress = 1.0 - clampf(weapon.cooldown / Weapon.BLASTER_CYCLE, 0.0, 1.0)
	if progress >= 0.0:
		meter(Rect2(Vector2(right - WIDTH, bottom - 6) * _unit, Vector2(WIDTH, 6) * _unit), progress, Kit.WHITE)
	var above := bottom - 74
	if loaded:
		words(Vector2(right, above), "+%d" % run.rounds_loaded, TITLE, Color(Kit.GOLD, smoothstep(0.0, .3, run.rounds_left)), HORIZONTAL_ALIGNMENT_RIGHT)
	elif low and not weapon.reloading and not weapon.switching:
		words(Vector2(right, above), controls.label("Reload") + "   Reload", LABEL, DANGER, HORIZONTAL_ALIGNMENT_RIGHT)
	if show_speed:
		var speed := player.velocity.slide(Vector3.UP).length()
		words(Vector2(right, above - 28), "Peak %.1f" % peak_speed, LABEL, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
		words(Vector2(right - 112, above - 28), "%.1f m/s" % speed, TITLE, Kit.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)

func draw_trial() -> void:
	var n := trial.splits.size()
	var total := Trial.Route.GATES.size()
	var pb := "—" if trial.best.is_empty() else clock(trial.best[-1])
	var reset := controls.label("Reset") + "   Restart"
	var title := "TRAVERSAL   /   %02d OF %02d" % [n, total]
	var detail := "Move to start     •     " + reset
	if trial.finished:
		title = "NEW PERSONAL BEST" if trial.record else "CIRCUIT COMPLETE"
		detail = reset + ("     PB not saved" if trial.save_failed else "")
	elif trial.started:
		var to_gate: Vector3 = Trial.Route.START + Trial.Route.GATES[n] - player.position
		var local := camera.global_basis.inverse() * to_gate
		var angle := atan2(local.x, -local.z)
		var turn := ""
		if absf(angle) > .65:
			turn = "LEFT   " if angle < 0.0 else "RIGHT   "
		detail = "%s%s    %d m" % [turn, Trial.Route.NAMES[n], roundi(to_gate.length())]
	var right := GUTTER + 344
	words(Vector2(GUTTER, 46), title, 18, Kit.GOLD)
	words(Vector2(GUTTER, 94), clock(trial.time), 44)
	words(Vector2(right, 92), "PB   " + pb, 18, Kit.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	words(Vector2(GUTTER, 125), detail, 20)
	if trial.finished:
		for i in n:
			var y := 168 + 26 * i
			words(Vector2(GUTTER, y), Trial.Route.NAMES[i], 17)
			words(Vector2(GUTTER + 232, y), clock(trial.splits[i]), 18, Kit.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
			if trial.has_delta:
				var gap := trial.differences[i]
				words(Vector2(right, y), "%+.2f" % gap, 18, Kit.GOLD if gap <= 0 else DANGER, HORIZONTAL_ALIGNMENT_RIGHT)
	elif n:
		words(Vector2(GUTTER, 156), "Split %02d    %s" % [n, clock(trial.splits[-1])], 18, MUTED)
		if trial.has_delta:
			words(Vector2(right, 156), "%+.2f s" % trial.delta, 19, Kit.GOLD if trial.delta <= 0 else DANGER, HORIZONTAL_ALIGNMENT_RIGHT)

# Three waves and then the Agent, filling up from left to right.
func draw_hunt() -> void:
	var stage: int = wave_spawner.stage
	var count: int = wave_spawner.WAVE_COUNT
	var final: bool = run.space >= run.SPACES
	var y := 40.0
	if not final:
		for i in count:
			var share: float = 1.0 if i + 1 < stage else (wave_spawner.progress() if i + 1 == stage else 0.0)
			meter(Rect2(Vector2(GUTTER + i * 68.0, y) * _unit, Vector2(60, 10) * _unit), share, Kit.WHITE)
	var there := stage > count
	var pulse := .75 + .25 * sin(Time.get_ticks_msec() * .008) if there else 1.0
	AgentSymbol.draw(self, Vector2(GUTTER + (0.0 if final else count * 68.0) + 14.0, y + 5.0) * _unit, 13.0 * _unit,
		Color(DANGER, pulse) if there else Color("6d7889"))

# What the run has picked up so far. The Build key says what each one does.
func draw_build() -> void:
	var at := Vector2(GUTTER + 14, 86)
	var placed := 0
	for id: String in run.build.upgrades:
		var middle := (at + Vector2((placed % 8) * 33, floorf(placed / 8.0) * 40)) * _unit
		Symbol.draw_owned(self, id, run.build.level(id), middle, 14.0 * _unit)
		var level: int = run.build.level(id)
		if run.build.top_level(id) > 1:
			for i in level:
				draw_rect(Rect2(middle + Vector2(-9 + i * 6.5, 16) * _unit, Vector2(5, 2.4) * _unit), Symbol.ink(id))
		placed += 1

# An open eye over the sight, with the time left under it.
func draw_spotted(area: Vector2) -> void:
	var at := Vector2(area.x * .5, area.y * .30)
	var lid := PackedVector2Array()
	for i in 25:
		var angle := TAU * i / 24.0
		lid.append((at + Vector2(cos(angle) * 19.0, sin(angle) * 9.0 * absf(sin(angle)))) * _unit)
	draw_polyline(lid, SHADOW, 5.0 * _unit, true)
	draw_polyline(lid, DANGER, 2.4 * _unit, true)
	draw_circle(at * _unit, 4.6 * _unit, DANGER, true, -1.0, true)
	words(at + Vector2(0, 34), "SPOTTED", LABEL, DANGER, HORIZONTAL_ALIGNMENT_CENTER)
	meter(Rect2((at + Vector2(-36, 42)) * _unit, Vector2(72, 4) * _unit), clampf(player.spotted / _spot_full, 0.0, 1.0), DANGER, 1.0)

# --- Co-op ---------------------------------------------------------------

func draw_group(area: Vector2) -> void:
	var coop = run.game.coop
	var middle := area.x * .5
	for id: int in coop.friends:
		mark_friend(coop.friends[id], coop.TINTS[coop.number_of(id) - 1])
	if coop.down():
		words(Vector2(middle, area.y * .42), "You are down", BANNER, DANGER, HORIZONTAL_ALIGNMENT_CENTER)
		var hope := "A teammate next to you can pick you up." if coop.others_up() else "Everyone is down."
		words(Vector2(middle, area.y * .42 + 34), hope, LABEL, Kit.WHITE, HORIZONTAL_ALIGNMENT_CENTER, false)
		if coop.rescue > 0.0:
			meter(Rect2(Vector2(middle - 110, area.y * .42 + 50) * _unit, Vector2(220, 10) * _unit), coop.rescue, Kit.GOLD)
	elif coop.held:
		words(Vector2(middle, area.y * .42), "Waiting for the others to choose", TITLE, Kit.WHITE, HORIZONTAL_ALIGNMENT_CENTER)

# A name and health over each teammate, held at the edge when out of view.
func mark_friend(friend: Walker, tint: Color) -> void:
	var at := friend.global_position + Vector3.UP * 2.5
	var local := camera.to_local(at)
	var bounds := Rect2(Vector2(60, 90) * _unit, size - Vector2(120, 210) * _unit)
	var pos := bounds.get_center()
	if local.z < -0.01:
		pos = camera.unproject_position(at)
	else:
		var across := Vector2(local.x, -local.y)
		pos += (across.normalized() if across.length_squared() > 1e-6 else Vector2.DOWN) * size.length()
	pos = pos.clamp(bounds.position, bounds.end)
	var down := friend.health <= 0
	var title := "Down" if down else "Player %d" % friend.slot
	viewport_text(pos, title, 17, DANGER if down else tint, HORIZONTAL_ALIGNMENT_CENTER)
	var bar := Rect2(pos + Vector2(-26, 5) * _unit, Vector2(52, 4) * _unit)
	if down:
		meter(bar, friend.rescue, Kit.GOLD)
	else:
		meter(bar, float(friend.health) / friend.max_health, tint)

func draw_wave() -> void:
	if wave_spawner.preparation_left > 0.0:
		words(Vector2(GUTTER, 50), wave_spawner.theme, TITLE, Kit.WHITE)
		return
	draw_hunt()

# Count down above the sight. The arc drains over one beat and resets
# with the next digit. Rasterize the pulse at the current window size.
func draw_countdown(area: Vector2, remaining: float) -> void:
	var count := ceili(remaining)
	var beat := count - remaining
	var pulse := 1.0 - smoothstep(0.0, .22, beat)
	var center := Vector2(size.x * .5, area.y * .20 * _unit).round()
	var radius := _unit * (49.0 + 4.0 * pulse)
	var opacity := smoothstep(0.0, .10, remaining)
	draw_circle(center, radius, Color(TRACK, .68 * opacity), true, -1.0, true)
	draw_arc(center, radius, 0, TAU, 96, Color(Kit.WHITE, .23 * opacity), _unit * 2, true)
	draw_arc(center, radius, -PI * .5, TAU * (1.0 - beat) - PI * .5, 96,
			Color(Kit.WHITE, opacity), _unit * 3, true)
	# The italic digits have unequal side bearings. Center the ink of this
	# exact glyph at its pulsing pixel size, including the baseline offset.
	var pixels := font_pixels(roundi(64.0 + 8.0 * pulse))
	var server := TextServerManager.get_primary_interface()
	var font: RID = DISPLAY.get_rids()[0]
	var glyph := server.font_get_glyph_index(font, pixels, str(count).unicode_at(0), 0)
	var key := Vector2i(pixels, 0)
	server.font_render_glyph(font, key, glyph)
	var offset := server.font_get_glyph_offset(font, key, glyph)
	var extent := server.font_get_glyph_size(font, key, glyph)
	var baseline := (center - offset - extent * .5).round()
	server.font_draw_glyph(font, get_canvas_item(), pixels, baseline, glyph, Color(Kit.WHITE, opacity))

func draw_run(area: Vector2) -> void:
	var middle := area.x * .5
	var top := 50.0
	if wave_spawner.preparation_left > 0.0:
		draw_countdown(area, wave_spawner.preparation_left)
		return
	draw_build()
	if run.boss and is_instance_valid(run.boss) and run.boss.hp > 0:
		var most := float(run.boss.maximum)
		var name_width := label_width(Catalog.title(run.boss.archetype), TITLE)
		words(Vector2(middle, top), Catalog.title(run.boss.archetype), TITLE, Kit.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
		for side: int in [-1, 1]:
			AgentSymbol.draw(self, Vector2(middle + side * (name_width * .5 + 24), top - 9) * _unit, 11.0 * _unit, DANGER)
		meter(Rect2(Vector2(middle - 230, top + 12) * _unit, Vector2(460, 10) * _unit), run.boss.hp / most, DANGER, 1.0)
		var lost: float = _boss_trail - run.boss.hp
		if lost > 0.0:
			slab(Rect2(Vector2(middle - 230 + 460 * run.boss.hp / most, top + 12) * _unit, Vector2(460 * lost / most, 10) * _unit), Color(Kit.WHITE, .7))
		if run.boss.warded:
			_draw_ward(middle, top)
		# Notches where the fight changes.
		var parts := 4 if "phase" in run.boss else (2 if run.boss.calls_guards else 1)
		for i in range(1, parts):
			var x: float = middle - 230 + 460.0 * i / parts
			draw_line(Vector2(x + 2, top + 10) * _unit, Vector2(x - 1, top + 24) * _unit, SHADOW, 3.0 * _unit)
	if _banner_left > 0.0:
		var shown := smoothstep(0.0, .45, _banner_left)
		if _banner != "":
			words(Vector2(middle, 186), _banner, LABEL, Color(Kit.GOLD, shown), HORIZONTAL_ALIGNMENT_CENTER)
		words(Vector2(middle, 236), _banner_title, BANNER, Color(_banner_tint, shown), HORIZONTAL_ALIGNMENT_CENTER)
	var loaded: String = run.loaded()
	if loaded != "":
		words(Vector2(middle, area.y - 74), loaded, LABEL, Kit.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	if run.landlord.line != "":
		var fade := smoothstep(0.0, .3, run.landlord.left)
		words(Vector2(GUTTER, area.y - 168), "“%s”" % run.landlord.line, LABEL, Color(Kit.PEARL, fade), HORIZONTAL_ALIGNMENT_LEFT, false)
	if run.notice_left > 0.0:
		var alpha := smoothstep(0.0, .4, run.notice_left)
		words(Vector2(GUTTER, area.y - 232), run.notice, TITLE, Color(Kit.GOLD, alpha))
		words(Vector2(GUTTER, area.y - 208), run.notice_detail, LABEL, Color(Kit.WHITE, alpha), HORIZONTAL_ALIGNMENT_LEFT, false)

# While guards keep the boss safe, its bar turns to glass over one mark each.
func _draw_ward(middle: float, top: float) -> void:
	slab(Rect2(Vector2(middle - 230, top + 12) * _unit, Vector2(460, 10) * _unit), Color(Kit.CYAN, .55 + .2 * sin(Time.get_ticks_msec() * .01)))
	var guards := enemies.filter(func(enemy: Enemy) -> bool: return enemy.guarding and enemy.hp > 0).size()
	for i in guards:
		_diamond(Vector2(middle + (i - (guards - 1) * .5) * 20.0, top + 38) * _unit, 6.0 * _unit, Kit.CYAN)

func _diamond(at: Vector2, extent: float, tint: Color) -> void:
	var shape := PackedVector2Array([at + Vector2(0, -extent), at + Vector2(extent, 0), at + Vector2(0, extent), at + Vector2(-extent, 0)])
	draw_colored_polygon(shape, tint)
	shape.append(shape[0])
	draw_polyline(shape, SHADOW, 1.3 * _unit, true)

# A soft edge glow. Damage flashes it, and low health keeps a faint one on.
func draw_edge_glow(strength: float) -> void:
	if strength <= 0.0:
		return
	var depth := minf(size.x, size.y) * .20
	var hot := Color(DANGER, strength)
	var cold := Color(DANGER, 0.0)
	var outer := [Vector2.ZERO, Vector2(size.x, 0), size, Vector2(0, size.y)]
	var inner := [Vector2(depth, depth), Vector2(size.x - depth, depth), size - Vector2(depth, depth), Vector2(depth, size.y - depth)]
	for i in 4:
		var j := (i + 1) % 4
		draw_polygon(PackedVector2Array([outer[i], outer[j], inner[j], inner[i]]), PackedColorArray([hot, hot, cold, cold]))

func draw_radar() -> void:
	var radius := roundf(RADAR_RADIUS * _unit)
	var center := Vector2(size.x - GUTTER * _unit - radius, RADAR_TOP * _unit + radius).round()
	var line := maxf(1.0, roundf(_unit))
	draw_circle(center, radius, TRACK, true, -1.0, true)
	draw_arc(center, radius, 0, TAU, 96, Color(MUTED, .65), line, true)
	draw_arc(center, radius * .5, 0, TAU, 64, Color(MUTED, .26), line, true)
	for i in 12:
		var axis := Vector2.UP.rotated(i * TAU / 12)
		var tick := 7.0 if i % 3 == 0 else 3.0
		draw_line(center + axis * (radius - tick * _unit), center + axis * radius,
			Kit.WHITE if i == 0 else MUTED, line, true)

	# Draw nearby enemies over the chevron, including those directly below.
	var nose := center + Vector2.UP * 6 * _unit
	for side: int in [-1, 1]:
		stroke(center + Vector2(side * 5, 4) * _unit, nose, Kit.WHITE, 2.5 * _unit)

	# Project onto the ground so looking up or down keeps distances stable.
	var forward := -camera.global_basis.z
	var ahead := Vector2(forward.x, forward.z).normalized()
	var right := Vector2(-ahead.y, ahead.x)
	if run and run.game.coop.active:
		for id: int in run.game.coop.friends:
			var apart: Vector3 = run.game.coop.friends[id].global_position - player.global_position
			var level := Vector2(apart.x, apart.z)
			var place := Vector2(level.dot(right), -level.dot(ahead)).limit_length(RADAR_RANGE)
			var spot := center + place * (radius / RADAR_RANGE)
			draw_circle(spot, 5.5 * _unit, SHADOW, true, -1.0, true)
			draw_circle(spot, 4.2 * _unit, run.game.coop.TINTS[run.game.coop.number_of(id) - 1], true, -1.0, true)
	for enemy in enemies:
		if not enemy.visible or enemy.hp <= 0:
			continue
		var offset := enemy.global_position - player.global_position
		var flat := Vector2(offset.x, offset.z)
		if flat.length_squared() > RADAR_RANGE * RADAR_RANGE:
			continue
		var relative := Vector2(flat.dot(right), -flat.dot(ahead))
		var point := center + relative * (radius / RADAR_RANGE)
		draw_contact(point, enemy, offset.y)

func draw_contact(point: Vector2, enemy: Enemy, height: float) -> void:
	if enemy.agent:
		AgentSymbol.draw(self, point, 9.0 * _unit, DANGER)
		return
	var tint := Kit.CYAN if enemy.guarding else (Kit.GOLD if enemy.cargo != "" else DANGER)
	# The three enemies that reserve attack tokens, plus wave leaders.
	var elite := enemy.archetype in ["STRIDER", "KESTREL", "WARDEN"] or Catalog.is_agent(enemy.archetype)
	var extent := (6.0 if elite else 3.5) * _unit
	if elite:
		var x := Vector2.RIGHT * extent
		var y := Vector2.DOWN * extent
		var diamond := PackedVector2Array([point - y, point + x, point + y, point - x])
		draw_colored_polygon(diamond, tint)
		diamond.append(diamond[0])
		draw_polyline(diamond, SHADOW, 1.3 * _unit, true)
	else:
		draw_circle(point, extent + _unit, SHADOW, true, -1.0, true)
		draw_circle(point, extent, tint, true, -1.0, true)
	if absf(height) >= RADAR_HEIGHT:
		var direction := signf(height)
		var tip := point + Vector2.UP * direction * (extent + 6 * _unit)
		for side: int in [-1, 1]:
			stroke(tip + Vector2(side * 3, direction * 3) * _unit, tip, tint, 1.6 * _unit)

func _draw() -> void:
	# The upgrade and results screens replace the HUD.
	if not player or (run and run.halted()):
		return
	var c := size * 0.5
	var danger := .12 if player.health <= LOW_HEALTH and not invulnerable else 0.0
	draw_edge_glow(maxf(danger, clampf(hurt / .24, 0.0, 1.0) * .5))
	_unit = maxf(.8, minf(size.x / 1440.0, size.y / 810.0))
	var area := size / _unit
	if trial:
		draw_trial()
	elif wave_spawner:
		if wave_spawner.preparation_left > wave_spawner.COUNTDOWN_SECONDS:
			return
		draw_wave()
		if run:
			draw_run(area)
			# Only the countdown and level name belong over the aerial view.
			if not camera.current:
				return
	var bottom := area.y - 32
	if _tech_left > 0.0 and not (trial and trial.finished):
		draw_tech(bottom)
	draw_vitals(bottom)
	if player.spotted > 0.0:
		draw_spotted(area)
	if run and run.game.coop.active:
		draw_group(area)
	if run:
		draw_momentum(area.x * .5, bottom)
		draw_lesson(area)
	draw_equipment(area.x - GUTTER, bottom)
	if combat_active and not (wave_spawner and wave_spawner.preparation_left > 0.0):
		draw_radar()
		for enemy in enemies:
			if enemy.visible and enemy.hp > 0:
				mark_enemy(enemy)
	var hook := player.hook
	if hook.has_candidate and not camera.is_position_behind(hook.candidate):
		var preview := camera.unproject_position(hook.candidate)
		if Rect2(Vector2.ZERO, size).grow(-14).has_point(preview):
			var tint := Kit.GOLD if hook.candidate_fresh else Kit.WHITE
			for i in range(4):
				var corner := Vector2.UP.rotated(i * PI / 2) * 11.0
				stroke(preview + corner, preview + corner * 0.6 + corner.orthogonal() * 0.4, tint, 1.5)
				stroke(preview + corner, preview + corner * 0.6 - corner.orthogonal() * 0.4, tint, 1.5)
			if is_instance_valid(hook.marked):
				# A second bracket marks an enemy, to tell it from a wall behind it.
				for i in range(4):
					var out := Vector2.ONE.rotated(i * PI / 2) * 13.0
					stroke(preview + out, preview + out - Vector2(out.x * .5, 0), tint, 2.0)
					stroke(preview + out, preview + out - Vector2(0, out.y * .5), tint, 2.0)
			elif hook.candidate_fresh:
				var dot := preview + Vector2.UP * 7.0
				draw_circle(dot, 4.0, SHADOW)
				draw_circle(dot, 3.0 if hook.launch_ready else 1.7, tint)
	if is_instance_valid(hook.barred) and not hook.deployed:
		var spent_on: Vector3 = hook.middle(hook.barred)
		if not camera.is_position_behind(spent_on):
			bracket(camera.unproject_position(spent_on), 13.0, Color(MUTED, .7))
	if hook.flying and not camera.is_position_behind(hook.point):
		var destination := camera.unproject_position(hook.point)
		draw_arc(destination, 7, 0, TAU, 24, SHADOW, 4, true)
		draw_arc(destination, 7, 0, TAU, 24, Kit.GOLD, 1.5, true)
	if hook.active and not camera.is_position_behind(hook.point):
		var anchor := camera.unproject_position(hook.point)
		anchor = anchor.clamp(Vector2(22, 22), size - Vector2(22, 22))
		var radius := 14.0 if hook.taut else 17.0
		for i in range(4):
			stroke(anchor + Vector2.UP.rotated(i * PI / 2) * radius,
				anchor + Vector2.UP.rotated((i + 1) * PI / 2) * radius,
				Kit.GOLD if hook.taut else Kit.WHITE)
	draw_sight(c)
	if diagnostics:
		var state := player.movement_label()
		var tension := "Taut" if hook.taut else "Slack"
		if not hook.active:
			tension = "Firing" if hook.flying else "Off"
		var cable_length := player.cable_mount().distance_to(hook.tip) if hook.flying else hook.length
		var hover_state := "Free" if player.hover_unlimited else ("Active" if player.hovering else ("Ready" if player.hover_charge >= motion.hover_min_start else "Locked"))
		var lines := [
			"%.1f m/s    %s" % [player.velocity.length(), state],
			"Rope    %.1f m    %s" % [cable_length, tension],
			"Release    %.2f → %.2f m/s" % [hook.speed_before, hook.speed_after],
			"Hover    %d%%    %s    +%d%%/s" % [roundi(player.hover_charge * 100.0), hover_state, roundi(player.hover_recharge_rate * 100.0)],
			"Frame    %.2f ms    %d FPS" % [frame_ms, Engine.get_frames_per_second()],
			"Shots    %d    Mismatch    %d" % [weapon.shots, weapon.mismatches]
		]
		var tech_row := lines.size()
		if not _last_tech.is_empty():
			lines.append("Last tech    " + _last_tech)
			lines.append("Horizontal    " + _tech_speed)
		var first := RADAR_TOP + RADAR_RADIUS * 2 + 34 if combat_active else 46.0
		for i in range(lines.size()):
			words(Vector2(area.x - GUTTER, first + 26 * i), lines[i], 18, Kit.GOLD if i == tech_row else Kit.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)

func draw_sight(c: Vector2) -> void:
	# The spread is projected from the weapon, independent of the HUD scale.
	var radius_px := 22.0 * _unit
	if weapon.kind == Weapon.Kind.SHOTGUN:
		var focal_length := c.y / tan(deg_to_rad(camera.fov) * .5)
		radius_px = focal_length * weapon.sight_spread
		for i in 8:
			var angle := (i + .5) * TAU / 8
			draw_arc(c, radius_px, angle - .18, angle + .18, 10, SHADOW, 3.5 * _unit, true)
			draw_arc(c, radius_px, angle - .18, angle + .18, 10, Kit.WHITE, 1.5 * _unit, true)
	elif weapon.kind == Weapon.Kind.LOCATOR:
		# Open corners. The darts only need a target near the middle.
		for i in 4:
			var out := Vector2.ONE.rotated(i * PI / 2) * 15 * _unit
			var bracket := PackedVector2Array([c + out - Vector2(out.x * .5, 0), c + out, c + out - Vector2(0, out.y * .5)])
			draw_polyline(bracket, SHADOW, 3.5 * _unit, true)
			draw_polyline(bracket, Kit.WHITE, 1.5 * _unit, true)
		mark_locks()
	elif weapon.kind == Weapon.Kind.BLASTER:
		for i in 3:
			var angle := PI / 2 + i * TAU / 3
			draw_arc(c, radius_px, angle - .62, angle + .62, 16, SHADOW, 4 * _unit, true)
			draw_arc(c, radius_px, angle - .62, angle + .62, 16, Kit.WHITE, 2 * _unit, true)
		mark_locks()
	var clearance := maxf(radius_px, 20.0 * _unit)
	# Keep both bars below the spread ring.
	var hook := player.hook
	if hook.taut:
		var center := c + Vector2.DOWN * (clearance + 12 * _unit)
		for side: int in [-1, 1]:
			var end := center + Vector2(side * 17, 0) * _unit
			draw_line(end, end + Vector2(0, -5) * _unit, Kit.WHITE, 2.5 * _unit, true)
			if hook.release_strength > 0.0:
				draw_line(end, end.lerp(center, hook.release_strength), Kit.GOLD, 2.5 * _unit, true)
	if _hover_gauge_alpha > 0.01:
		var gauge := Rect2(c + Vector2(-29 * _unit, clearance + 22 * _unit), Vector2(58, 4) * _unit)
		draw_hover_meter(gauge, _hover_gauge_alpha * (1.0 if player.hovering or not player.is_on_floor() else .5))
	var hit_color := Kit.GOLD if weapon.weak else (MUTED if weapon.armored else Kit.WHITE)
	if weapon.damage_time > 0:
		var at := c + Vector2(clearance + 12 * _unit, -6 * _unit)
		viewport_text(at, str(weapon.last_damage), 22, Color(hit_color, smoothstep(0.0, .12, weapon.damage_time)))
	draw_circle(c, 4 * _unit, SHADOW, true, -1, true)
	draw_circle(c, 2.35 * _unit, Color.WHITE, true, -1, true)
	if weapon.obstructed:
		stroke(c + Vector2(-5, 5) * _unit, c + Vector2(5, -5) * _unit, DANGER, 2.5 * _unit)
	if weapon.hit_time > 0:
		for i in range(4):
			var d := Vector2.RIGHT.rotated(PI / 4 + i * PI / 2) * _unit
			var tip := c + d * (21 if weapon.lethal else 14)
			stroke(c + d * 6, tip, hit_color, 2.6 * _unit)
			if weapon.armored and not weapon.weak:
				stroke(tip - d.orthogonal() * 3, tip + d.orthogonal() * 3, hit_color, 2 * _unit)

# A small diamond on each enemy that darts are chasing.
func mark_locks() -> void:
	var seen: Array[Node3D] = []
	for item in rounds.rounds:
		if item.aim == null or seen.has(item.aim):
			continue
		seen.append(item.aim)
		var at := Rounds.center(item.aim)
		if camera.is_position_behind(at):
			continue
		var spot := camera.unproject_position(at)
		var diamond := PackedVector2Array()
		for i in 5:
			diamond.append(spot + Vector2.UP.rotated(i * PI / 2) * 11 * _unit)
		draw_polyline(diamond, SHADOW, 4 * _unit, true)
		draw_polyline(diamond, Kit.CYAN, 2 * _unit, true)

# Mark only what the player needs to find or answer: attacks, salvage and
# larger enemies in view. Off-screen arrows are for attacks, salvage and the
# last few enemies.
func mark_enemy(enemy: Enemy) -> void:
	var at := enemy.position + Vector3.UP * enemy.marker_height
	var local := camera.to_local(at)
	var low := Vector2(32, 32 * _unit + 20)
	var bounds := Rect2(low, size - Vector2(32, 55) - low)
	var pos := Vector2.ZERO
	var on_screen := false
	if local.z < -0.01:
		pos = camera.unproject_position(at)
		on_screen = bounds.has_point(pos)
	else:
		var across := Vector2(local.x, -local.y)
		pos = bounds.get_center() + (across.normalized() if across.length_squared() > 1e-6 else Vector2.DOWN) * size.length()
	var cargo := enemy.cargo != ""
	var boss: bool = run != null and enemy == run.boss
	var color := Color(Kit.WHITE, .75)
	if enemy.threat_urgent:
		color = DANGER
	elif enemy.guarding:
		color = Kit.CYAN
	elif (cargo and not enemy.agent) or enemy.threat_label != "":
		color = Kit.GOLD
	var top := pos
	if on_screen:
		if enemy.is_fodder and not enemy.threat_urgent and not enemy.guarding:
			return
		if enemy.agent:
			# Bigger and brighter while it winds up an attack.
			AgentSymbol.draw(self, pos + Vector2(0, -8) * _unit, (15.0 if enemy.threat_urgent else 11.0) * _unit, DANGER)
			return
		if enemy.guarding:
			_diamond(pos, 7.0 * _unit, color)
			return
		var reach := (.6 if enemy.is_fodder else .8) * _unit
		for s: int in [-1, 1]:
			stroke(pos + Vector2(s * 12, -7) * reach, pos, color, 3.0 * _unit)
		top = pos + Vector2(0, -11) * _unit
		if enemy.hp < enemy.maximum and not enemy.is_fodder and not boss:
			var bar := Rect2(pos + Vector2(-22, -17) * _unit, Vector2(44, 4) * _unit)
			meter(bar, float(enemy.hp) / enemy.maximum, color)
			top = bar.position + Vector2(bar.size.x * .5, -4 * _unit)
	else:
		if not (enemy.threat_urgent or cargo or boss or enemy.agent or enemy.guarding or enemies.size() <= 4):
			return
		# Arrows ride an oval around the sight, clear of everything at the edges.
		var middle := size * .5
		var heading := (pos - middle).normalized()
		pos = middle + heading * Vector2(size.x * .36, size.y * .33)
		var tip := pos + heading * 9.0 * _unit
		var side := heading.orthogonal() * 8.0 * _unit
		stroke(tip - heading * 12.0 * _unit + side, tip, color, 3.5 * _unit)
		stroke(tip - heading * 12.0 * _unit - side, tip, color, 3.5 * _unit)
		if enemy.agent:
			AgentSymbol.draw(self, pos - heading * 20.0 * _unit, 10.0 * _unit, DANGER)
		top = pos + Vector2(0, -20 if heading.y >= 0 else 30) * _unit
	# A run shows its attacks. Free Practice also names them.
	if enemy.threat_label != "" and not run:
		warning_text(top + Vector2(0, -6) * _unit, enemy.threat_label, color)
