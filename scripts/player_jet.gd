extends Node3D

## Player F-22 Raptor controller: real GLB, smooth War Thunder chase camera
## (horizon-damped ±16°, 16m back / +4m up), sea-floor autopilot, compact dual
## afterburners, and continuous wingtip vapor ribbons.

signal player_stats_changed(speed_kts: int, alt_m: int, throttle: float, hp: float, afterburner: bool)
signal player_destroyed

@export var min_speed: float = 82.0
@export var cruise_speed: float = 165.0
@export var max_speed: float = 245.0
@export var afterburner_speed: float = 340.0
@export var max_hp: float = 100.0

var velocity: Vector3 = Vector3(0, 0, -165)
var current_speed: float = 165.0
var throttle: float = 0.72
var afterburner: bool = false
var firing: bool = false
var hp: float = 100.0
var alive: bool = true

var stick_input: Vector2 = Vector2.ZERO
var _roll_vel: float = 0.0
var _pitch_vel: float = 0.0
var _yaw_vel: float = 0.0
var _fire_cd: float = 0.0
var _muzzle_side: float = 1.0
var _shake: float = 0.0
var _haptic_cd: float = 0.0
var _stats_cd: float = 0.0
var _respawn_timer: float = 0.0

var model_root: Node3D
var camera: Camera3D
var _cam_pos: Vector3
var _cam_look: Vector3
var _cam_bank: float = 0.0
var _ocean: Node3D
var _fx: Node3D
var _env_setup: Node3D

var _burner_emitters: Array[GPUParticles3D] = []
var _trail_handles: Array[Dictionary] = []
var _smoke_emitter: GPUParticles3D

func _ready() -> void:
	add_to_group("player")
	_ocean = get_node_or_null("../Ocean")
	_fx = get_node_or_null("../FXWeapons")
	_env_setup = get_node_or_null("../EnvironmentSetup")
	_sync_ocean_sun()
	_load_jet_model()
	_setup_camera()
	_setup_fx_emitters()

func _sync_ocean_sun() -> void:
	if _ocean is MeshInstance3D and _env_setup and _env_setup.get("sun_light") != null:
		var mat := (_ocean as MeshInstance3D).get_active_material(0) as ShaderMaterial
		if mat:
			var sun_l := _env_setup.get("sun_light") as DirectionalLight3D
			mat.set_shader_parameter("sun_dir", sun_l.global_transform.basis.z.normalized())

func _load_jet_model() -> void:
	model_root = Node3D.new()
	model_root.name = "ModelRoot"
	add_child(model_root)

	var packed := load("res://assets/models/player_jet.glb") as PackedScene
	if packed == null:
		push_error("Failed to load res://assets/models/player_jet.glb")
		return
	var jet := packed.instantiate()
	model_root.add_child(jet)
	jet.rotation.y = PI * 0.5
	_hide_landing_nodes(jet)
	_normalize_model(jet, 19.0)

func _hide_landing_nodes(node: Node) -> void:
	var low := node.name.to_lower()
	if "landingon" in low or "landingoff" in low:
		if node is Node3D:
			(node as Node3D).visible = false
	for c in node.get_children():
		_hide_landing_nodes(c)

func _normalize_model(jet: Node3D, target_len: float) -> void:
	var aabb := _calc_aabb(jet, Transform3D.IDENTITY)
	var max_dim := maxf(aabb.size.x, maxf(aabb.size.y, aabb.size.z))
	if max_dim > 0.01:
		var s := target_len / max_dim
		jet.scale = Vector3.ONE * s
		jet.position = -aabb.get_center() * s

func _calc_aabb(node: Node, xf: Transform3D) -> AABB:
	var cur := xf
	if node is Node3D:
		cur = xf * (node as Node3D).transform
	var total := AABB()
	var has := false
	if node is MeshInstance3D and (node as MeshInstance3D).visible:
		var mi := node as MeshInstance3D
		if mi.mesh:
			total = cur * mi.mesh.get_aabb(); has = true
	for c in node.get_children():
		var cb := _calc_aabb(c, cur)
		if cb.size != Vector3.ZERO:
			total = total.merge(cb) if has else cb
			has = true
	return total

func _setup_camera() -> void:
	camera = Camera3D.new()
	camera.name = "ChaseCamera"
	camera.top_level = true
	camera.fov = 62.0
	camera.near = 0.6
	camera.far = 9000.0
	_cam_pos = global_position + Vector3(0.0, 4.0, 16.5)
	_cam_look = global_position + Vector3(0.0, 1.2, -32.0)
	var init_basis := Transform3D(Basis.IDENTITY, _cam_pos).looking_at(_cam_look, Vector3.UP).basis
	camera.transform = Transform3D(init_basis, _cam_pos)
	camera.current = true
	add_child(camera)

func _setup_fx_emitters() -> void:
	if _fx == null: return
	# Compact dual F-22 nozzle exhaust cones
	for sx in [-0.96, 0.96]:
		if _fx.has_method("create_afterburner_emitter"):
			var ab: GPUParticles3D = _fx.call("create_afterburner_emitter")
			ab.position = Vector3(sx, 0.08, 8.6)
			add_child(ab)
			_burner_emitters.append(ab)
	# Continuous wingtip vapor ribbon anchors (no bubble dots)
	for wx in [-6.75, 6.75]:
		var anchor := Node3D.new()
		anchor.position = Vector3(wx, 0.14, 3.6)
		add_child(anchor)
		if _fx.has_method("add_wingtip_trail"):
			var th: Dictionary = _fx.call("add_wingtip_trail", anchor)
			_trail_handles.append(th)
	if _fx.has_method("create_damage_smoke"):
		_smoke_emitter = _fx.call("create_damage_smoke")
		_smoke_emitter.position = Vector3(0, 0.25, 7.2)
		_smoke_emitter.emitting = false
		add_child(_smoke_emitter)

func set_flight_input(stick: Vector2, thr: float, ab: bool, fire: bool) -> void:
	stick_input = stick.limit_length(1.0)
	throttle = clampf(thr, 0.0, 1.0)
	afterburner = ab
	firing = fire

func apply_damage(amount: float) -> void:
	if not alive: return
	hp = maxf(0.0, hp - amount)
	_shake = minf(0.9, _shake + 0.28)
	if _smoke_emitter:
		_smoke_emitter.emitting = hp < 55.0
	if hp <= 0.0:
		alive = false
		_respawn_timer = 3.0
		if model_root: model_root.visible = false
		for th in _trail_handles: th.active = false
		if _fx and _fx.has_method("spawn_explosion"):
			_fx.call("spawn_explosion", global_position, 1.8)
		player_destroyed.emit()

func _physics_process(delta: float) -> void:
	if not alive:
		_respawn_timer -= delta
		if _respawn_timer <= 0.0:
			hp = max_hp
			alive = true
			global_position = Vector3(0, 320, 0)
			basis = Basis.IDENTITY
			current_speed = cruise_speed
			_cam_pos = global_position + Vector3(0.0, 4.0, 16.5)
			_cam_look = global_position + Vector3(0.0, 1.2, -32.0)
			if model_root: model_root.visible = true
			if _smoke_emitter: _smoke_emitter.emitting = false
		return

	_read_keyboard_fallback()

	var target_roll := -stick_input.x * 2.0
	var target_pitch := -stick_input.y * 1.12
	var target_yaw := -stick_input.x * 0.45

	if stick_input.length() < 0.06:
		var bank := clampf(global_transform.basis.x.y, -1.0, 1.0)
		target_roll = -bank * 1.55

	_roll_vel = lerpf(_roll_vel, target_roll, delta * 5.2)
	_pitch_vel = lerpf(_pitch_vel, target_pitch, delta * 4.5)
	_yaw_vel = lerpf(_yaw_vel, target_yaw, delta * 3.8)

	rotate_object_local(Vector3.BACK, -_roll_vel * delta)
	rotate_object_local(Vector3.RIGHT, _pitch_vel * delta)
	rotate_y(_yaw_vel * delta)

	# Soft pull-up autopilot prevents jet & camera from ever dipping under water
	var fwd := -global_transform.basis.z.normalized()
	if global_position.y < 78.0 and fwd.y < 0.22:
		var urgency := clampf((78.0 - global_position.y) / 56.0, 0.0, 1.0)
		var flat := Vector3(fwd.x, lerpf(fwd.y, 0.28, delta * (2.5 + 6.5 * urgency)), fwd.z).normalized()
		var cur_up := global_transform.basis.y.lerp(Vector3.UP, delta * 3.0 * urgency).normalized()
		if absf(flat.dot(cur_up)) > 0.98: cur_up = Vector3.RIGHT
		look_at(global_position + flat * 25.0, cur_up)
		fwd = flat

	var target_spd := lerpf(min_speed, max_speed, throttle)
	if afterburner:
		target_spd = afterburner_speed
	current_speed = lerpf(current_speed, target_spd, delta * (2.5 if afterburner else 1.3))

	velocity = fwd * current_speed
	global_position += velocity * delta
	if global_position.y < 16.0:
		global_position.y = 16.0
	elif global_position.y > 1600.0:
		global_position.y = 1600.0

	if _ocean:
		_ocean.global_position = Vector3(global_position.x, 0.0, global_position.z)

	for ab in _burner_emitters:
		ab.emitting = afterburner or throttle > 0.80
		ab.speed_scale = 1.45 if afterburner else 0.78
	var show_trails := current_speed > 180.0 or absf(_pitch_vel) > 0.42 or afterburner
	for th in _trail_handles:
		th.active = show_trails

	_fire_cd -= delta
	_haptic_cd -= delta
	if firing and _fire_cd <= 0.0 and _fx and _fx.has_method("fire_cannon"):
		_fire_cd = 0.068
		_muzzle_side = -_muzzle_side
		var muzzle := global_position + global_transform.basis * Vector3(_muzzle_side * 1.45, -0.32, -8.2)
		_fx.call("fire_cannon", muzzle, fwd, velocity, true)
		_shake = minf(0.55, _shake + 0.03)
		if _haptic_cd <= 0.0 and OS.has_feature("mobile"):
			_haptic_cd = 0.085
			Input.vibrate_handheld(16)

	_update_camera(delta, fwd)

	_stats_cd -= delta
	if _stats_cd <= 0.0:
		_stats_cd = 0.06
		player_stats_changed.emit(int(current_speed * 1.9438), int(global_position.y), throttle, hp, afterburner)

func _read_keyboard_fallback() -> void:
	if OS.has_feature("mobile"): return
	var kx := Input.get_axis("ui_left", "ui_right")
	var ky := Input.get_axis("ui_up", "ui_down")
	if absf(kx) > 0.01 or absf(ky) > 0.01:
		stick_input = Vector2(kx, ky)
	if Input.is_key_pressed(KEY_SHIFT):
		afterburner = true
	if Input.is_key_pressed(KEY_SPACE):
		firing = true

func _update_camera(delta: float, fwd: Vector3) -> void:
	if camera == null or not camera.is_inside_tree(): return
	# Smooth War Thunder chase camera: 15.5-18m behind, +4m up, horizon-damped ±16°
	var chase_dist := 18.0 if afterburner else 15.5
	var chase_fwd := Vector3(fwd.x, clampf(fwd.y, -0.52, 0.52), fwd.z).normalized()
	var desired_pos := global_position - chase_fwd * chase_dist + Vector3.UP * 4.0
	desired_pos.y = maxf(desired_pos.y, 12.0)

	_cam_pos = _cam_pos.lerp(desired_pos, clampf(delta * 10.5, 0.0, 1.0))
	_cam_pos.y = maxf(_cam_pos.y, 12.0)

	var desired_look := global_position + fwd * 36.0 + Vector3.UP * 1.0
	desired_look.y = maxf(desired_look.y, 12.0)
	_cam_look = _cam_look.lerp(desired_look, clampf(delta * 14.0, 0.0, 1.0))

	_shake = maxf(0.0, _shake - delta * 2.8)
	var shake_off := Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), 0.0) * _shake * 0.24
	if afterburner:
		shake_off += Vector3(randf_range(-0.04, 0.04), randf_range(-0.04, 0.04), 0.0)

	camera.global_position = _cam_pos + shake_off

	# Subtle horizon-damped bank clamped strictly to ±16° (±0.28 rad)
	var raw_bank := asin(clampf(global_transform.basis.x.y, -1.0, 1.0))
	var target_bank := clampf(raw_bank * 0.30, -0.28, 0.28)
	_cam_bank = lerpf(_cam_bank, target_bank, clampf(delta * 4.8, 0.0, 1.0))
	var look_dir := (_cam_look - camera.global_position).normalized()
	var cam_up := Vector3.UP.rotated(look_dir, -_cam_bank).normalized()
	if absf(look_dir.dot(cam_up)) > 0.98:
		cam_up = Vector3.RIGHT
	camera.look_at(_cam_look, cam_up)

	var spd_ratio := clampf((current_speed - min_speed) / (afterburner_speed - min_speed), 0.0, 1.0)
	camera.fov = lerpf(camera.fov, lerpf(60.0, 78.0, spd_ratio), delta * 4.2)
