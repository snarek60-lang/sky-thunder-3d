extends CanvasLayer

## Touch-first War Thunder-style HUD scaled for 1280x720 landscape (~2x larger
## stick, FIRE/AB buttons, throttle bar, reticle, and telemetry typography).

var _player: Node3D
var _enemies: Node
var _fx: Node
var _draw_ctrl: Control

var _stick_touch_id: int = -1
var _stick_vec: Vector2 = Vector2.ZERO
var _throttle_touch_id: int = -1
var _throttle: float = 0.72
var _fire_touch_id: int = -1
var _firing: bool = false
var _ab_touch_id: int = -1
var _afterburner: bool = false

var _spd_kts: int = 320
var _alt_m: int = 320
var _hp: float = 100.0
var _kills: int = 0
var _hit_flash: float = 0.0

func _ready() -> void:
	if OS.has_feature("mobile"):
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE)
	_player = get_node_or_null("../PlayerJet")
	_enemies = get_node_or_null("../EnemyManager")
	_fx = get_node_or_null("../FXWeapons")

	_draw_ctrl = Control.new()
	_draw_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_draw_ctrl.mouse_filter = Control.MOUSE_FILTER_STOP
	_draw_ctrl.draw.connect(_on_draw_hud)
	add_child(_draw_ctrl)

	if _player and _player.has_signal("player_stats_changed"):
		_player.connect("player_stats_changed", _on_stats)
	if _enemies and _enemies.has_signal("kill_count_changed"):
		_enemies.connect("kill_count_changed", func(k): _kills = k)
	if _fx and _fx.has_signal("hit_confirmed"):
		_fx.connect("hit_confirmed", func(_p): _hit_flash = 0.18)

func _on_stats(spd: int, alt: int, thr: float, hp: float, ab: bool) -> void:
	_spd_kts = spd; _alt_m = alt; _hp = hp
	if _throttle_touch_id == -1: _throttle = thr
	_afterburner = ab or _ab_touch_id != -1

func _layout() -> Dictionary:
	var s := _draw_ctrl.size
	if s.x < 10.0 or s.y < 10.0:
		s = Vector2(1280.0, 720.0)
	return {
		"stick_c": Vector2(maxf(200.0, s.x * 0.165), s.y - 145.0),
		"stick_r": 98.0,
		"thr_rect": Rect2(28.0, s.y * 0.22, 36.0, s.y * 0.50),
		"fire_c": Vector2(s.x - 125.0, s.y - 130.0),
		"fire_r": 76.0,
		"ab_c": Vector2(s.x - 268.0, s.y - 98.0),
		"ab_r": 52.0,
	}

func _input(event: InputEvent) -> void:
	var L := _layout()
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		var p := t.position
		if t.pressed:
			if p.distance_to(L.fire_c) <= L.fire_r * 1.28:
				_fire_touch_id = t.index; _firing = true
			elif p.distance_to(L.ab_c) <= L.ab_r * 1.32:
				_ab_touch_id = t.index; _afterburner = true
			elif (L.thr_rect as Rect2).grow(28.0).has_point(p):
				_throttle_touch_id = t.index; _update_throttle(p.y, L.thr_rect)
			elif p.x < _draw_ctrl.size.x * 0.50 and _stick_touch_id == -1:
				_stick_touch_id = t.index; _update_stick(p, L.stick_c, L.stick_r)
		else:
			if t.index == _fire_touch_id: _fire_touch_id = -1; _firing = false
			elif t.index == _ab_touch_id: _ab_touch_id = -1; _afterburner = false
			elif t.index == _throttle_touch_id: _throttle_touch_id = -1
			elif t.index == _stick_touch_id: _stick_touch_id = -1; _stick_vec = Vector2.ZERO
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _stick_touch_id:
			_update_stick(d.position, L.stick_c, L.stick_r)
		elif d.index == _throttle_touch_id:
			_update_throttle(d.position.y, L.thr_rect)

func _update_stick(p: Vector2, center: Vector2, radius: float) -> void:
	_stick_vec = ((p - center) / radius).limit_length(1.0)

func _update_throttle(py: float, r: Rect2) -> void:
	_throttle = clampf(1.0 - (py - r.position.y) / maxf(1.0, r.size.y), 0.0, 1.0)

func _process(delta: float) -> void:
	_hit_flash = maxf(0.0, _hit_flash - delta)
	if is_instance_valid(_player) and _player.has_method("set_flight_input"):
		_player.call("set_flight_input", _stick_vec, _throttle, _afterburner, _firing)
	_draw_ctrl.queue_redraw()

func _on_draw_hud() -> void:
	var c := _draw_ctrl
	var s := c.size
	var center := s * 0.5
	var L := _layout()
	var font := ThemeDB.fallback_font

	# Center boresight reticle
	var ret_col := Color(0.55, 1.0, 0.72, 0.82)
	c.draw_arc(center, 18.0, 0.0, TAU, 28, ret_col, 2.2, true)
	c.draw_line(center + Vector2(-34, 0), center + Vector2(-14, 0), ret_col, 2.2)
	c.draw_line(center + Vector2(14, 0), center + Vector2(34, 0), ret_col, 2.2)
	c.draw_line(center + Vector2(0, -24), center + Vector2(0, -10), ret_col, 2.2)

	if _hit_flash > 0.0:
		var hc := Color(1.0, 0.78, 0.35, clampf(_hit_flash * 6.0, 0.0, 1.0))
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				c.draw_line(center + Vector2(sx * 10, sy * 10), center + Vector2(sx * 26, sy * 26), hc, 3.0)

	_draw_targets(c, s, font)

	# Large crisp top telemetry strip
	var fps := Engine.get_frames_per_second()
	var fps_col := Color(0.45, 1.0, 0.55) if fps >= 90 else (Color(1.0, 0.78, 0.35) if fps >= 55 else Color(1.0, 0.35, 0.3))
	c.draw_string(font, Vector2(28, 38), "SPD %d  ALT %d  KILLS %d" % [_spd_kts, _alt_m, _kills], HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(0.96, 0.97, 1.0, 0.94))
	c.draw_string(font, Vector2(s.x - 140, 38), "%d FPS" % fps, HORIZONTAL_ALIGNMENT_RIGHT, 114, 22, fps_col)

	# HP bar top-center
	var hp_w := 210.0
	var hp_r := Rect2(center.x - hp_w * 0.5, 22.0, hp_w, 12.0)
	c.draw_rect(hp_r, Color(0.06, 0.08, 0.12, 0.62), true)
	var hp_col := Color(0.42, 0.96, 0.55) if _hp > 45.0 else Color(1.0, 0.36, 0.25)
	c.draw_rect(Rect2(hp_r.position, Vector2(hp_w * clampf(_hp / 100.0, 0.0, 1.0), 12.0)), hp_col, true)

	# Throttle bar
	var tr: Rect2 = L.thr_rect
	c.draw_rect(tr, Color(0.04, 0.07, 0.12, 0.48), true)
	c.draw_rect(tr, Color(0.88, 0.92, 0.98, 0.55), false, 2.5)
	var fill_h := tr.size.y * _throttle
	var tcol := Color(1.0, 0.52, 0.22, 0.85) if _afterburner else Color(0.40, 0.86, 1.0, 0.78)
	c.draw_rect(Rect2(tr.position.x + 3, tr.end.y - fill_h, tr.size.x - 6, fill_h), tcol, true)
	c.draw_string(font, Vector2(tr.position.x - 4, tr.position.y - 10), "THR", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(0.95, 0.97, 1.0, 0.9))

	# Large Virtual Stick
	var sc: Vector2 = L.stick_c
	var sr: float = L.stick_r
	c.draw_circle(sc, sr, Color(0.05, 0.09, 0.14, 0.30))
	c.draw_arc(sc, sr, 0.0, TAU, 40, Color(0.86, 0.92, 1.0, 0.48), 3.0, true)
	c.draw_circle(sc + _stick_vec * sr * 0.68, 34.0, Color(0.92, 0.96, 1.0, 0.50 if _stick_touch_id != -1 else 0.30))

	# FIRE button
	var fc: Vector2 = L.fire_c
	var fr: float = L.fire_r
	c.draw_circle(fc, fr, Color(0.95, 0.24, 0.16, 0.76 if _firing else 0.42))
	c.draw_arc(fc, fr, 0.0, TAU, 36, Color(1.0, 0.68, 0.50, 0.86), 3.2, true)
	c.draw_string(font, fc + Vector2(-42, 8), "FIRE", HORIZONTAL_ALIGNMENT_CENTER, 84, 26, Color(1, 1, 1, 0.96))

	# AB button
	var ac: Vector2 = L.ab_c
	var ar: float = L.ab_r
	c.draw_circle(ac, ar, Color(0.20, 0.72, 1.0, 0.78 if _afterburner else 0.36))
	c.draw_arc(ac, ar, 0.0, TAU, 28, Color(0.72, 0.94, 1.0, 0.85), 2.8, true)
	c.draw_string(font, ac + Vector2(-32, 8), "AB", HORIZONTAL_ALIGNMENT_CENTER, 64, 24, Color(1, 1, 1, 0.96))

func _draw_targets(c: Control, s: Vector2, font: Font) -> void:
	if not is_instance_valid(_player) or not is_instance_valid(_enemies): return
	var cam := _player.get("camera") as Camera3D
	if cam == null or not _enemies.has_method("get_targets_data"): return
	var targets: Array = _enemies.call("get_targets_data")
	var best_dist := 99999.0
	var best_t: Dictionary = {}

	for t in targets:
		var pos: Vector3 = t.pos
		var d := _player.global_position.distance_to(pos)
		if d < best_dist:
			best_dist = d; best_t = t
		if cam.is_position_behind(pos): continue
		var sp := cam.unproject_position(pos)
		if sp.x >= 0 and sp.x <= s.x and sp.y >= 0 and sp.y <= s.y:
			var col := Color(1.0, 0.32, 0.24, 0.90)
			c.draw_rect(Rect2(sp - Vector2(20, 20), Vector2(40, 40)), col, false, 2.4)
			c.draw_rect(Rect2(sp + Vector2(-20, -28), Vector2(40.0 * t.hp_ratio, 5.0)), col, true)
			c.draw_string(font, sp + Vector2(-28, 38), "%dm" % int(d), HORIZONTAL_ALIGNMENT_CENTER, 56, 16, col)

	if not best_t.is_empty():
		var e_pos: Vector3 = best_t.pos
		var e_vel: Vector3 = best_t.vel
		var lead_pos := e_pos + e_vel * (best_dist / 920.0)
		if not cam.is_position_behind(lead_pos):
			var lp := cam.unproject_position(lead_pos)
			if lp.x >= 20 and lp.x <= s.x - 20 and lp.y >= 20 and lp.y <= s.y - 20:
				var lc := Color(1.0, 0.88, 0.38, 0.92)
				c.draw_arc(lp, 16.0, 0.0, TAU, 24, lc, 2.4, true)
				if not cam.is_position_behind(e_pos):
					c.draw_line(cam.unproject_position(e_pos), lp, Color(1.0, 0.82, 0.3, 0.50), 1.8)
		else:
			var dir_c := (e_pos - cam.global_position).normalized()
			var local_d := cam.global_transform.basis.inverse() * dir_c
			var edge := (s * 0.5) + Vector2(local_d.x, -local_d.y).normalized() * (minf(s.x, s.y) * 0.39)
			c.draw_circle(edge, 9.0, Color(1.0, 0.32, 0.22, 0.88))
