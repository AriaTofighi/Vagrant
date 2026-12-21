extends Control

const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
const Target = preload("res://combat/target.gd")
const Enemy = preload("res://combat/enemy.gd")
const Weapon = preload("res://combat/weapon.gd")
const Controls = preload("res://player/controls.gd")
const Motion = preload("res://tuning/motion.gd")
const DISPLAY = preload("res://art/fonts/BarlowSemiCondensed-ExtraBoldItalic.ttf")
const SHADOW := Color(0, 0, 0, .94)
const MUTED := Color("bdc3cc")
const TRACK := Color("414756")
const HEALTH := Color("f34449")
const DANGER := Color("ff8171")
const GUTTER := 38.0
const WIDTH := 276.0
const TECH_SECONDS := 1.5
const Trial = preload("res://traversal_trial.gd")
var _display := FontVariation.new()
var _unit := 1.0
var _recent_hp := 0.0
var trial: Trial
var wave_spawner: Node = null
var show_speed := false
var peak_speed := 0.0
var combat_active := false
var _chain := 0
var player: Walker
# The benchmark runway still marks its single legacy Pursuer.
var pursuer: Target
var enemies: Array[Target] = []
var camera: Camera3D
var weapon: Weapon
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

# Profiles face inward. Coordinates are local to a 104 × 32 drawing.
var _carbine := PackedVector2Array([
	Vector2(0, 9), Vector2(18, 9), Vector2(18, 6), Vector2(46, 6),
	Vector2(49, 1), Vector2(59, 1), Vector2(59, 6), Vector2(70, 6),
	Vector2(74, 10), Vector2(90, 10), Vector2(95, 7), Vector2(104, 7),
	Vector2(104, 23), Vector2(99, 23), Vector2(88, 16), Vector2(73, 16),
	Vector2(78, 29), Vector2(70, 29), Vector2(64, 19), Vector2(53, 19),
	Vector2(49, 31), Vector2(39, 29), Vector2(43, 17), Vector2(20, 17),
	Vector2(18, 14), Vector2(0, 14)
])
var _shotgun := PackedVector2Array([
	Vector2(0, 5), Vector2(56, 5), Vector2(59, 3), Vector2(68, 3),
	Vector2(72, 8), Vector2(85, 10), Vector2(100, 7), Vector2(104, 9),
	Vector2(104, 26), Vector2(98, 26), Vector2(75, 16), Vector2(66, 18),
	Vector2(48, 18), Vector2(46, 15), Vector2(5, 15), Vector2(5, 11),
	Vector2(0, 11)
])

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

# Latch the event on the physics tick. A render frame can span several ticks.
func track_tech(before: float, dt: float) -> void:
	peak_speed = maxf(peak_speed, player.velocity.slide(Vector3.UP).length())
	_tech_left = maxf(0.0, _tech_left - dt)
	var previous := _last_tech
	if player.skim_gain > 0.0:
		_last_tech = "WALL SKIM"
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
	_tech_speed = "%.1f → %.1f m/s" % [before, after]
	_tech_left = TECH_SECONDS

func track_hover(dt: float) -> void:
	_hover_flash = maxf(0.0, _hover_flash - dt)
	if player.hover_gain > 0.0001:
		var base := maxf(0.0, player.hover_charge - player.hover_gain)
		_hover_flash_from = minf(_hover_flash_from, base) if _hover_flash > 0.0 else base
		_hover_flash = 0.38
	var show_gauge := player.hovering or (not player.is_on_floor() and player.hover_charge < 0.999) or _hover_flash > 0.0
	_hover_gauge_alpha = move_toward(_hover_gauge_alpha, 1.0 if show_gauge else 0.0, dt * (10.0 if show_gauge else 4.0))

func draw_tech(bottom: float) -> void:
	var alpha := smoothstep(0.0, .24, _tech_left)
	var baseline := bottom - (152 if show_speed else 127)
	words(Vector2(GUTTER, baseline), _last_tech, 23, Color(Kit.GOLD, alpha))
	if _chain > 1:
		words(Vector2(GUTTER + WIDTH, baseline), "×%d" % _chain, 23, Color(Kit.WHITE, alpha), HORIZONTAL_ALIGNMENT_RIGHT)
	if show_speed:
		words(Vector2(GUTTER, bottom - 127), _tech_speed, 18, Color(Kit.WHITE, alpha))

# Convert layout units before rasterization. Scaling a cached glyph texture
# with the canvas transform makes the strokes soft at fractional scales.
func font_pixels(points: int) -> int:
	return maxi(14, roundi(points * _unit))

func label_width(title: String, points: int) -> float:
	return _display.get_string_size(title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, font_pixels(points)).x / _unit

func words(at: Vector2, title: String, points: int, color := Kit.WHITE, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	viewport_text(at * _unit, title, points, color, align)

func viewport_text(at: Vector2, title: String, points: int, color: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var pixels := font_pixels(points)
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
	var w := label_width(title, 24) * _unit
	at.x = clampf(at.x, w / 2 + 16, size.x - w / 2 - 16)
	viewport_text(at, title, 24, color, HORIZONTAL_ALIGNMENT_CENTER)

func stroke(a: Vector2, b: Vector2, color: Color, width := 2.0) -> void:
	draw_line(a, b, SHADOW, width + 2.5, true)
	draw_line(a, b, color, width, true)

func clock(seconds: float) -> String:
	# Round once so a time just below a minute cannot display as 00:60.00.
	var hundredths := roundi(seconds * 100.0)
	return "%02d:%02d.%02d" % [floori(hundredths / 6000.0), floori(hundredths / 100.0) % 60, hundredths % 100]

func meter(rect: Rect2, fraction: float, tint: Color, alpha := 1.0) -> void:
	rect = Rect2(rect.position.round(), rect.size.round())
	draw_rect(rect, Color(TRACK, alpha))
	if fraction > 0.0:
		draw_rect(Rect2(rect.position, Vector2(roundf(rect.size.x * minf(fraction, 1.0)), rect.size.y)), Color(tint, alpha))

func resource_bar(origin: Vector2, fraction: float, cells: int, tint: Color, trail := 0.0) -> void:
	var at := (origin * _unit).round()
	var height := roundf(12 * _unit)
	var gap := roundf((1.25 if cells > 10 else 2.0) * _unit)
	var pitch := (roundf(WIDTH * _unit) + gap) / cells
	# Round each boundary independently. Leave the gaps clear even during damage.
	for i in cells:
		var left := roundf(i * pitch)
		var width := roundf((i + 1) * pitch) - gap - left
		var rect := Rect2(at.x + left, at.y, width, height)
		var fill := clampf(fraction * cells - i, 0.0, 1.0)
		meter(rect, fill, tint)
		var recent := clampf(trail * cells - i, 0.0, 1.0)
		if recent > fill:
			var start := roundf(width * fill)
			var length := roundf(width * recent) - start
			draw_rect(Rect2(rect.position.x + start, at.y, length, height), Color(Kit.WHITE, .65))

func draw_vitals(bottom: float) -> void:
	var right := GUTTER + WIDTH
	var health_color := DANGER if player.health <= 30 and not invulnerable else Kit.WHITE
	if invulnerable:
		words(Vector2(GUTTER, bottom - 63), "Invulnerable", 23)
	else:
		var hp := str(player.health)
		words(Vector2(GUTTER, bottom - 62), hp, 46, health_color)
		words(Vector2(GUTTER + label_width(hp, 46) + 8, bottom - 63), "HP", 18, health_color)
	if not player.is_on_floor():
		var dash_tint := Kit.GOLD if player.dash_ready else MUTED
		words(Vector2(right - 26, bottom - 64), "Dash" if player.dash_ready else "Used", 18, dash_tint, HORIZONTAL_ALIGNMENT_RIGHT)
		for i in range(2 if player.dash_ready else 1):
			var tip := (Vector2(right - i * 9, bottom - 70) * _unit).round()
			var arrow := PackedVector2Array([tip - Vector2(6, 6) * _unit, tip, tip + Vector2(-6, 6) * _unit])
			draw_polyline(arrow, SHADOW, 6 * _unit, true)
			draw_polyline(arrow, dash_tint, 3 * _unit, true)
	resource_bar(Vector2(GUTTER, bottom - 51), player.health / 100.0, 10, HEALTH, _recent_hp / 100.0)
	var available := player.hover_unlimited or player.hovering or player.hover_charge >= motion.hover_min_start
	var label := "Hover" if available else "Recharging"
	words(Vector2(GUTTER, bottom - 15), label, 17, Kit.WHITE if available else MUTED)
	if player.hover_unlimited:
		words(Vector2(right, bottom - 15), "Free", 17, Kit.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	draw_hover_meter(Rect2(Vector2(GUTTER, bottom - 7) * _unit, Vector2(WIDTH, 7) * _unit), 1.0)

func draw_hover_meter(rect: Rect2, alpha: float) -> void:
	rect = Rect2(rect.position.round(), rect.size.round())
	var charge := 1.0 if player.hover_unlimited else clampf(player.hover_charge, 0.0, 1.0)
	var available := player.hovering or charge >= motion.hover_min_start
	var tint := Kit.GOLD if available else MUTED
	meter(rect, charge, tint, alpha)
	if not player.hover_unlimited and _hover_flash > 0.0 and charge > _hover_flash_from:
		var start := rect.position.x + roundf(rect.size.x * _hover_flash_from)
		var width := rect.position.x + roundf(rect.size.x * charge) - start
		draw_rect(Rect2(start, rect.position.y, width, rect.size.y), Color(Kit.WHITE, smoothstep(0.0, .38, _hover_flash) * alpha))
	if not available:
		var threshold := rect.position.x + rect.size.x * motion.hover_min_start
		draw_rect(Rect2(threshold - 1, rect.position.y - 1, 2, rect.size.y + 2), Color(Kit.WHITE, alpha))

func draw_weapon_icon(origin: Vector2, shotgun: bool) -> void:
	var transform_px := Transform2D(0.0, Vector2.ONE * _unit, 0.0, (origin * _unit).round())
	var offset := (Vector2(2, 3) * _unit).round()
	draw_weapon_shape(transform_px.translated(offset), shotgun, Color(SHADOW, .64))
	draw_weapon_shape(transform_px, shotgun, Kit.WHITE)

func draw_weapon_shape(transform_px: Transform2D, shotgun: bool, tint: Color) -> void:
	if shotgun:
		var lever := transform_px * PackedVector2Array([
			Vector2(52, 16), Vector2(56, 23), Vector2(74, 28), Vector2(80, 26), Vector2(76, 15)
		])
		draw_polyline(lever, tint, 3 * _unit, true)
	var profile := transform_px * (_shotgun if shotgun else _carbine)
	draw_colored_polygon(profile, tint)

func draw_equipment(right: float, bottom: float) -> void:
	var x := right - WIDTH
	if show_speed:
		var speed := player.velocity.slide(Vector3.UP).length()
		words(Vector2(x + 83, bottom - 126), "%.1f" % speed, 34, Kit.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
		words(Vector2(x + 91, bottom - 127), "m/s", 17, MUTED)
		words(Vector2(right, bottom - 127), "Peak  %.1f" % peak_speed, 18, Kit.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	var shotgun := weapon.kind == Weapon.Kind.SHOTGUN
	var low := not weapon.unlimited and weapon.ammo * 4 <= weapon.capacity
	var tint := DANGER if low else Kit.WHITE
	draw_weapon_icon(Vector2(x, bottom - 92), shotgun)
	if weapon.unlimited:
		words(Vector2(right, bottom - 62), "Free", 34, Kit.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)
	else:
		var capacity := "/ %d" % weapon.capacity
		var rounds_x := right - label_width(capacity, 20) - 8
		words(Vector2(rounds_x, bottom - 62), str(weapon.ammo), 46, tint, HORIZONTAL_ALIGNMENT_RIGHT)
		words(Vector2(right, bottom - 63), capacity, 20, MUTED, HORIZONTAL_ALIGNMENT_RIGHT)
	resource_bar(Vector2(x, bottom - 51), float(weapon.ammo) / weapon.capacity, weapon.capacity, DANGER if low else Kit.GOLD)

	# Keep each loaded shell visible throughout a reload. Time runs on a separate strip.
	var progress := -1.0
	var prompt := ""
	if weapon.switching:
		progress = 1.0 - weapon.switch_left / Weapon.SWITCH_TIME
		prompt = "Switching"
	elif weapon.reloading:
		progress = weapon.reload_progress
		prompt = "Reloading"
	elif shotgun and weapon.cooldown > 0.0:
		progress = weapon.lever_progress
		prompt = "Cycling"
	elif not weapon.unlimited and weapon.ammo < weapon.capacity:
		prompt = controls.label("Reload") + "   Reload"
	var weapon_name := "Lever shotgun" if shotgun else "Carbine"
	# A long custom binding takes priority over the redundant weapon name.
	if prompt.is_empty() or label_width(weapon_name, 17) + label_width(prompt, 17) + 12 <= WIDTH:
		words(Vector2(x, bottom - 15), weapon_name, 17)
	if not prompt.is_empty():
		words(Vector2(right, bottom - 15), prompt, 17, Kit.GOLD if progress >= 0.0 else tint, HORIZONTAL_ALIGNMENT_RIGHT)
	if progress >= 0.0:
		meter(Rect2(Vector2(x, bottom - 7) * _unit, Vector2(WIDTH, 7) * _unit), progress, Kit.GOLD)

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

func draw_wave() -> void:
	var wave_num: int = wave_spawner.wave
	var kills: int = wave_spawner.total_kills
	var left: int = wave_spawner.remaining_in_wave
	var breather: float = wave_spawner.breather_left
	var title := "WAVE %02d" % maxi(1, wave_num)
	words(Vector2(GUTTER, 46), "WAVE ARENA", 18, Kit.GOLD)
	words(Vector2(GUTTER, 94), title, 44, Kit.WHITE)
	var status := ("WAVE CLEARED   •   NEXT IN %.1f S" % breather) if breather > 0.0 else ("HOSTILES   %02d" % left)
	words(Vector2(GUTTER, 125), status, 20, Kit.GOLD if breather > 0.0 else DANGER)
	words(Vector2(GUTTER, 154), "KILLS   %d" % kills, 18, MUTED)

func _draw() -> void:
	if not player:
		return
	var c := size * 0.5
	if hurt > 0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(DANGER, hurt * 0.65), false, 32)
	_unit = maxf(.8, minf(size.x / 1440.0, size.y / 810.0))
	var area := size / _unit
	if trial:
		draw_trial()
	elif wave_spawner:
		draw_wave()
	var bottom := area.y - 32
	if _tech_left > 0.0 and not (trial and trial.finished):
		draw_tech(bottom)
	draw_vitals(bottom)
	draw_equipment(area.x - GUTTER, bottom)
	if combat_active:
		if pursuer and pursuer.visible:
			mark_agent()
		for enemy in enemies:
			if enemy is Enemy and enemy.visible and enemy.hp > 0:
				mark_enemy(enemy as Enemy)
	var hook := player.hook
	if hook.has_candidate and not camera.is_position_behind(hook.candidate):
		var preview := camera.unproject_position(hook.candidate)
		if Rect2(Vector2.ZERO, size).grow(-14).has_point(preview):
			var tint := Kit.GOLD if hook.candidate_fresh else Kit.WHITE
			for i in range(4):
				var corner := Vector2.UP.rotated(i * PI / 2) * 11.0
				stroke(preview + corner, preview + corner * 0.6 + corner.orthogonal() * 0.4, tint, 1.5)
				stroke(preview + corner, preview + corner * 0.6 - corner.orthogonal() * 0.4, tint, 1.5)
			if hook.candidate_fresh:
				var dot := preview + Vector2.UP * 7.0
				draw_circle(dot, 4.0, SHADOW)
				draw_circle(dot, 3.0 if hook.launch_ready else 1.7, tint)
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
		for i in range(lines.size()):
			words(Vector2(area.x - GUTTER, 46 + 26 * i), lines[i], 18, Kit.GOLD if i == tech_row else Kit.WHITE, HORIZONTAL_ALIGNMENT_RIGHT)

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
	var clearance := maxf(radius_px, 20.0 * _unit)
	# Keep both bars below the spread ring even while zooming.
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
		draw_hover_meter(gauge, _hover_gauge_alpha)
	if weapon.focus != null and weapon.focus.hp > 0 and weapon.focus.kind != Target.Kind.PLATE:
		var bar := Rect2(c + Vector2(-42 * _unit, -clearance - 20 * _unit), Vector2(84, 5) * _unit)
		meter(bar, float(weapon.focus.hp) / weapon.focus.maximum, Kit.GOLD)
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

func mark_agent() -> void:
	var at := pursuer.position + Vector3.UP * 3.65
	var local := camera.to_local(at)
	var pos := camera.unproject_position(at) if local.z < -0.01 else size * 0.5 + Vector2(local.x, 1.0).normalized() * size.length()
	pos = pos.clamp(Vector2(32, 32 * _unit + 20), size - Vector2(32, 55))
	var warning := pursuer.phase == Target.Phase.WINDUP
	var color := DANGER if warning else Kit.GOLD
	for s: int in [-1, 1]:
		stroke(pos + Vector2(s * 12, -7), pos, color, 4.0)
	if warning:
		warning_text(pos + Vector2(0, -17), "DASH")
	elif pursuer.phase == Target.Phase.RECOVER:
		warning_text(pos + Vector2(0, -17), "FLANK", Kit.GOLD)

# Chevron over each live enemy. Off-screen or behind the camera, it rides
# the screen edge as an arrow pointing toward the threat.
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
	var color := DANGER if enemy.threat_urgent else Kit.GOLD
	var top := pos
	if on_screen:
		var chevron_scale := 0.65 if enemy.is_fodder else 1.0
		for s: int in [-1, 1]:
			stroke(pos + Vector2(s * 12, -7) * chevron_scale, pos, color, 3.0 if enemy.is_fodder else 4.0)
		top = pos + Vector2(0, -11)
		if enemy.hp < enemy.maximum and not enemy.is_fodder:
			var bar := Rect2(pos + Vector2(-22, -17) * _unit, Vector2(44, 4) * _unit)
			draw_rect(bar.grow(1), Color(SHADOW, .7))
			meter(bar, float(enemy.hp) / enemy.maximum, color)
			top = bar.position + Vector2(bar.size.x * .5, -4)
	elif enemy.is_fodder and not enemy.threat_urgent:
		return
	else:
		# Slide the marker along the ray from the centre to the nearest edge.
		var middle := bounds.get_center()
		var offset := pos - middle
		var half := bounds.size * .5
		var fit := minf(half.x / maxf(absf(offset.x), .001), half.y / maxf(absf(offset.y), .001))
		pos = middle + offset * minf(fit, 1.0)
		var heading := offset.normalized()
		var tip := pos + heading * 9.0
		var side := heading.orthogonal() * 9.0
		stroke(tip - heading * 14.0 + side, tip, color, 4.0)
		stroke(tip - heading * 14.0 - side, tip, color, 4.0)
		top = pos + Vector2(0, -20 if heading.y >= 0 else 30)
	if enemy.threat_label != "":
		warning_text(top + Vector2(0, -6), enemy.threat_label, color)
