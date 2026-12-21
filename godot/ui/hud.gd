extends Control

const Kit = preload("res://art/kit.gd")
const Walker = preload("res://player/walker.gd")
const Target = preload("res://combat/target.gd")
const Weapon = preload("res://combat/weapon.gd")
const Controls = preload("res://player/controls.gd")
const Motion = preload("res://tuning/motion.gd")
const DISPLAY = preload("res://art/fonts/ChakraPetch-Bold.ttf")
const TEXT = preload("res://art/fonts/ChakraPetch-SemiBold.ttf")
const SHADOW := Color(0.035, 0.05, 0.088, 0.88)
const TYPE := Color("1e223e")
const LABEL := Color("82381f")
const TECH_SECONDS := 1.5
const Trial = preload("res://traversal_trial.gd")
var trial: Trial
var show_speed := false
var peak_speed := 0.0
var combat_active := false
var attacks_enabled := true
var _chain := 0
var player: Walker
var pursuer: Target
var camera: Camera3D
var weapon: Weapon
var controls: Controls
var motion: Motion
var time := 0.0
var combat_time := 0.0
var free_practice := false
var victory := false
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

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _process(delta: float) -> void:
	frame_ms = lerpf(frame_ms, delta * 1000, 0.1)
	queue_redraw()

func clear_tech() -> void:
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
	elif player.roll_cancelled:
		_last_tech = "ROLL CANCEL"
	elif player.vault == Walker.Vault.HOP:
		_last_tech = "VAULT HOP"
	elif player.vault == Walker.Vault.SLIDE:
		_last_tech = "VAULT SLIDE"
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
	var x := 20.0 - 12.0 * (1.0 - smoothstep(0.0, .10, TECH_SECONDS - _tech_left))
	var top := bottom - 143.0
	draw_rect(Rect2(x, top, 250, 64), Color(SHADOW, SHADOW.a * alpha))
	draw_rect(Rect2(x, top, 4, 64), Color(Kit.CYAN, alpha))
	words(Vector2(x + 14, top + 27), _last_tech, 23, Color(Kit.CYAN, alpha))
	if _chain > 1:
		words(Vector2(x + 201, top + 27), "×%d" % _chain, 20, Color(Kit.GOLD, alpha))
	words(Vector2(x + 14, top + 52), _tech_speed, 19, Color(Color.WHITE, alpha))

func words(at: Vector2, title: String, points: int, color := Color.WHITE, center := false) -> void:
	var font: Font = DISPLAY if points >= 23 else TEXT
	if center:
		at.x -= font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x * 0.5
	draw_string(font, at, title, HORIZONTAL_ALIGNMENT_LEFT, -1, points, color)

func warning_text(at: Vector2, title: String, color := Color("ff7960")) -> void:
	var w := DISPLAY.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
	at.x = clampf(at.x, w / 2 + 16, size.x - w / 2 - 16)
	draw_rect(Rect2(at.x - w / 2 - 10, at.y - 25, w + 20, 33), SHADOW)
	words(at, title, 24, color, true)

func stroke(a: Vector2, b: Vector2, color: Color, width := 2.0) -> void:
	draw_line(a, b, SHADOW, width + 2.5, true)
	draw_line(a, b, color, width, true)

func clock(seconds: float) -> String:
	# Round once so a time just below a minute cannot display as 00:60.00.
	var hundredths := roundi(seconds * 100.0)
	return "%02d:%02d.%02d" % [floori(hundredths / 6000.0), floori(hundredths / 100.0) % 60, hundredths % 100]

func backing(x: float, y: float, w: float, h: float) -> void:
	var p := Vector2(x,y)
	draw_colored_polygon(PackedVector2Array([p, p + Vector2(w,0), p + Vector2(w,h-11),
		p + Vector2(w-11,h), p + Vector2(0,h)]), Color(.98,.955,.92,.73))

func draw_trial() -> void:
	var n := trial.splits.size()
	var total := Trial.Route.GATES.size()
	var pb := "—" if trial.best.is_empty() else clock(trial.best[-1])
	var reset := controls.label("Reset") + "   Retry"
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
	draw_rect(Rect2(20, 18, 371, 148 if n else 112), SHADOW)
	draw_rect(Rect2(20, 18, 4, 148 if n else 112), Kit.GOLD)
	words(Vector2(36, 45), title, 19, Kit.CYAN)
	words(Vector2(36, 82), clock(trial.time), 34)
	words(Vector2(218, 79), "PB   " + pb, 19, Kit.GOLD)
	words(Vector2(36, 113), detail, 20)
	if n:
		words(Vector2(36, 146), "Split %02d    %s" % [n, clock(trial.splits[-1])], 19)
		if trial.has_delta:
			words(Vector2(242, 146), "%+.2f s" % trial.delta, 19, Kit.CYAN if trial.delta <= 0 else Kit.CORAL)
	if trial.finished:
		draw_rect(Rect2(20, 170, 371, 254), SHADOW)
		for i in n:
			var y := 194 + 24 * i
			words(Vector2(36, y), Trial.Route.NAMES[i], 17)
			words(Vector2(175, y), clock(trial.splits[i]), 17)
			if trial.has_delta:
				var gap := trial.differences[i]
				words(Vector2(288, y), "%+.2f" % gap, 17, Kit.CYAN if gap <= 0 else Kit.CORAL)

func _draw() -> void:
	if not player:
		return
	var c := size * 0.5
	var margin := 34.0
	if hurt > 0:
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 0.13, 0.08, hurt * 0.65), false, 32)
	if trial:
		draw_trial()
	elif free_practice:
		backing(20, 18, 310, 65)
		words(Vector2(margin, 46), "FREE PRACTICE", 24, TYPE)
		words(Vector2(margin, 70), "Esc    Practice settings" if attacks_enabled else "Enemy attacks off", 18, LABEL)
	elif not victory:
		backing(20, 18, 415, 81)
		words(Vector2(margin, 46), "TRIAL   " + clock(time), 20, LABEL)
		if combat_time > 0.0:
			words(Vector2(margin + 198, 46), "FIGHT   " + clock(combat_time), 20, TYPE)
		words(Vector2(margin, 85), "DEFEAT THE PURSUER", 34, TYPE)
	else:
		backing(20, 18, 415, 109)
		words(Vector2(margin, 46), "PURSUER DEFEATED", 29, LABEL)
		words(Vector2(margin, 79), "TRIAL   " + clock(time), 20, TYPE)
		words(Vector2(margin + 198, 79), "FIGHT   " + clock(combat_time), 20, TYPE)
		words(Vector2(margin, 113), controls.label("Reset") + "    Reset course", 21, TYPE)
	if combat_active and pursuer.visible:
		mark_agent()
	var health := player.health
	var bottom := size.y - 42
	if show_speed:
		var speed := player.velocity.slide(Vector3.UP).length()
		var x := size.x - 290.0
		draw_rect(Rect2(x, bottom - 105, 270, 41), SHADOW)
		words(Vector2(x + 14, bottom - 77), "%.1f m/s" % speed, 22, Kit.CYAN)
		words(Vector2(x + 142, bottom - 77), "PEAK  %.1f" % peak_speed, 18, Kit.GOLD)
	if _tech_left > 0.0 and not (trial and trial.finished):
		draw_tech(bottom)
	backing(20, bottom - 68, 257 if invulnerable else (209 if player.is_on_floor() else 250), 89)
	backing(size.x-290, bottom-55, 270, 74)
	draw_rect(Rect2(margin, bottom - 24, 180, 8), Color(1, .94, .86, .7))
	draw_rect(Rect2(margin, bottom - 24, 1.8 * health, 8), Kit.CORAL if health < 31 else TYPE)
	words(Vector2(margin, bottom - 36), "%d HP" % health if not invulnerable else "INVULNERABLE", 27, TYPE)
	var min_start := motion.hover_min_start if motion else 0.15
	var hover_fraction := 1.0 if player.hover_unlimited else clampf(player.hover_charge, 0.0, 1.0)
	var hover_ready := player.hover_unlimited or player.hovering or player.hover_charge >= min_start
	var flash_start := clampf(_hover_flash_from, 0.0, 1.0)
	var hover_label := "HOVER   FREE" if player.hover_unlimited else "HOVER   " + controls.label("Hover")
	words(Vector2(margin, bottom + 1), hover_label, 15, Color("007983") if hover_ready else LABEL)
	var hover_bar := Rect2(margin, bottom + 6, 180, 7)
	draw_rect(hover_bar, Color(1, .94, .86, .7))
	var hover_fill := Kit.CYAN if player.hovering else (Color("007983") if hover_ready else Color(.22, .27, .42, .45))
	if hover_fraction > 0.0:
		draw_rect(Rect2(hover_bar.position, Vector2(hover_bar.size.x * hover_fraction, hover_bar.size.y)), hover_fill)
	if not player.hover_unlimited and _hover_flash > 0.0 and hover_fraction > flash_start:
		var flash_x := hover_bar.position.x + hover_bar.size.x * flash_start
		var flash_w := hover_bar.size.x * (hover_fraction - flash_start)
		draw_rect(Rect2(flash_x, hover_bar.position.y, flash_w, hover_bar.size.y), Color(Kit.GOLD, smoothstep(0.0, 0.38, _hover_flash)))
	if player.hovering:
		draw_rect(hover_bar.grow(1.0), SHADOW, false, 1.0)
	if not player.hover_unlimited and not hover_ready:
		draw_rect(Rect2(hover_bar.position.x + hover_bar.size.x * min_start - 1.0, hover_bar.position.y - 1.0, 2.0, hover_bar.size.y + 2.0), TYPE)
	var shotgun := weapon.kind == Weapon.Kind.SHOTGUN
	var left := size.x - 276
	words(Vector2(left, bottom - 28), "LEVER SHOTGUN" if shotgun else "CARBINE", 20, TYPE)
	var rounds := "%d / %d" % [weapon.ammo, weapon.capacity]
	if weapon.unlimited:
		rounds = "FREE"
	words(Vector2(size.x - 78, bottom - 28), rounds, 23, LABEL if weapon.ammo <= weapon.capacity / 4 else TYPE, true)
	var progress := float(weapon.ammo) / weapon.capacity
	if weapon.switching:
		progress = 1.0 - weapon.switch_left / Weapon.SWITCH_TIME
	elif weapon.reloading:
		progress = weapon.reload_progress
	elif shotgun:
		progress = 1.0 - clampf(weapon.cooldown / Weapon.CYCLE, 0, 1)
	draw_rect(Rect2(left, bottom - 21, 240, 4), SHADOW)
	draw_rect(Rect2(left, bottom - 21, 240 * progress, 4), LABEL)
	var prompt := controls.label("Previous") + "    Switch weapon"
	if weapon.switching:
		prompt = "SWITCHING"
	elif weapon.reloading:
		prompt = "RELOADING"
	elif weapon.ammo == 0:
		prompt = "EMPTY"
	elif weapon.ammo < weapon.capacity:
		prompt = controls.label("Reload") + "    Reload"
	words(Vector2(left, bottom + 5), prompt, 19, TYPE)
	var hook := player.hook
	if hook.has_candidate and not camera.is_position_behind(hook.candidate):
		var preview := camera.unproject_position(hook.candidate)
		if Rect2(Vector2.ZERO, size).grow(-14).has_point(preview):
			var tint := Kit.CYAN if hook.candidate_fresh else Kit.WHITE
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
		draw_arc(destination, 7, 0, TAU, 24, Kit.CYAN, 1.5, true)
	if hook.active and not camera.is_position_behind(hook.point):
		var anchor := camera.unproject_position(hook.point)
		anchor = anchor.clamp(Vector2(22, 22), size - Vector2(22, 22))
		var radius := 14.0 if hook.taut else 17.0
		for i in range(4):
			stroke(anchor + Vector2.UP.rotated(i * PI / 2) * radius,
				anchor + Vector2.UP.rotated((i + 1) * PI / 2) * radius,
				Kit.CYAN if hook.taut else Kit.WHITE)
	# A loaded cable stays readable even when the anchor is behind the camera.
	# The two gold segments meet at the maximum available release bonus.
	if hook.taut:
		var center := c + Vector2.DOWN * 29
		for side: int in [-1, 1]:
			var end := center + Vector2(side * 17, 0)
			stroke(end, end + Vector2(0, -5), Kit.CYAN, 2.5)
			if hook.release_strength > 0.0:
				stroke(end, end.lerp(center, hook.release_strength), Kit.GOLD, 2.5)
	if _hover_gauge_alpha > 0.01:
		var gauge := Rect2(c + Vector2(-28.0, 38.0), Vector2(56.0, 3.0))
		draw_rect(gauge.grow(1.0), Color(SHADOW, SHADOW.a * _hover_gauge_alpha))
		var gauge_fill := Color(Kit.CYAN, _hover_gauge_alpha) if hover_ready else Color(0.42, 0.50, 0.64, _hover_gauge_alpha)
		if hover_fraction > 0.0:
			draw_rect(Rect2(gauge.position, Vector2(gauge.size.x * hover_fraction, gauge.size.y)), gauge_fill)
		if not player.hover_unlimited and _hover_flash > 0.0 and hover_fraction > flash_start:
			var flash_x := gauge.position.x + gauge.size.x * flash_start
			var flash_w := gauge.size.x * (hover_fraction - flash_start)
			draw_rect(Rect2(flash_x, gauge.position.y, flash_w, gauge.size.y), Color(Kit.GOLD, smoothstep(0.0, 0.38, _hover_flash) * _hover_gauge_alpha))
		if not player.hover_unlimited and not hover_ready:
			draw_rect(Rect2(gauge.position.x + gauge.size.x * min_start - 1.0, gauge.position.y - 1.0, 2.0, gauge.size.y + 2.0), Color(Kit.WHITE, _hover_gauge_alpha))
	if not player.is_on_floor():
		var ready_color := Color("007983") if player.dash_ready else Color(.22,.27,.42,.32)
		for step in range(2):
			var tip := Vector2(margin + 201 + 9 * step, bottom - 14)
			draw_polyline(PackedVector2Array([tip + Vector2(-6, -6), tip, tip + Vector2(-6, 6)]), ready_color, 3.0, true)
	var radius_px := 22.0
	if shotgun:
		var focal_length := c.y / tan(deg_to_rad(camera.fov) * .5)
		radius_px = focal_length * weapon.sight_spread
		for i in 8:
			var angle := (i + .5) * TAU / 8
			draw_arc(c, radius_px, angle - .18, angle + .18, 10, SHADOW, 3.5, true)
			draw_arc(c, radius_px, angle - .18, angle + .18, 10, Kit.WHITE, 1.5, true)
	if not player.kick_normal.is_zero_approx():
		var hint := controls.label("Jump") + "   WALL KICK"
		var pos := c + Vector2.UP * (radius_px + 40.0)
		var width := TEXT.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
		draw_rect(Rect2(pos.x - width * .5 - 10, pos.y - 20, width + 20, 28), SHADOW)
		words(pos, hint, 18, Kit.CYAN, true)
	if weapon.focus != null and weapon.focus.hp > 0 and weapon.focus.kind != Target.Kind.PLATE:
		draw_rect(Rect2(c.x - 42, c.y - radius_px - 20, 84, 5), SHADOW)
		draw_rect(Rect2(c.x - 42, c.y - radius_px - 20, 84.0 * weapon.focus.hp / weapon.focus.maximum, 5), Kit.GOLD)
	var hit_color := Kit.GOLD if weapon.weak else (Kit.CYAN if weapon.armored else Kit.WHITE)
	if weapon.damage_time > 0:
		var at := c + Vector2(radius_px + 12, -6)
		var amount := str(weapon.last_damage)
		draw_string_outline(TEXT, at, amount, HORIZONTAL_ALIGNMENT_LEFT, -1, 21, 5, SHADOW)
		words(at, amount, 21, hit_color)
	draw_circle(c, 4, SHADOW)
	draw_circle(c, 2.35, Color.WHITE)
	if weapon.obstructed:
		stroke(c + Vector2(-5, 5), c + Vector2(5, -5), Kit.CORAL, 2.5)
	if weapon.hit_time > 0:
		for i in range(4):
			var d := Vector2.RIGHT.rotated(PI / 4 + i * PI / 2)
			stroke(c + d * 6, c + d * (21 if weapon.lethal else 14), hit_color, 2.6)
	if diagnostics:
		var state := player.movement_label()
		var tension := "Taut" if hook.taut else "Slack"
		if not hook.active:
			tension = "Firing" if hook.flying else "Off"
		var cable_length := player.cable_mount().distance_to(hook.tip) if hook.flying else hook.length
		var hover_state := "Free" if player.hover_unlimited else ("Active" if player.hovering else ("Ready" if player.hover_charge >= min_start else "Locked"))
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
		draw_rect(Rect2(size.x - 382, 24, 358, 28 + 30 * lines.size()), SHADOW)
		for i in range(lines.size()):
			words(Vector2(size.x - 364, 57 + 30 * i), lines[i], 20, Kit.CYAN if i == tech_row else Color.WHITE)

func mark_agent() -> void:
	var at := pursuer.position + Vector3.UP * 3.65
	var local := camera.to_local(at)
	var pos := camera.unproject_position(at) if local.z < -0.01 else size * 0.5 + Vector2(local.x, 1.0).normalized() * size.length()
	pos = pos.clamp(Vector2(32, 49), size - Vector2(32, 55))
	var warning := pursuer.phase == Target.Phase.WINDUP
	var color := Kit.CORAL if warning else Kit.GOLD
	for s: int in [-1, 1]:
		stroke(pos + Vector2(s * 12, -7), pos, color, 4.0)
	if warning:
		warning_text(pos + Vector2(0, -17), "DASH")
	elif pursuer.phase == Target.Phase.RECOVER:
		warning_text(pos + Vector2(0, -17), "FLANK", Kit.GOLD)
