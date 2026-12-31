extends Node3D

## Enemy Su-57 Felon squadron manager & dogfight AI.

signal kill_count_changed(kills: int)

@export var max_enemies: int = 4
var kills: int = 0

var _enemy_scene: PackedScene
var _enemies: Array[Dictionary] = []
var _player: Node3D
var _fx: Node3D
var _respawn_queue: Array[float] = []

func _ready() -> void:
	_enemy_scene = load("res://assets/models/enemy_jet.glb") as PackedScene
	_player = get_node_or_null("../PlayerJet")
	_fx = get_node_or_null("../FXWeapons")
	if _enemy_scene == null:
		push_error("Failed to load res://assets/models/enemy_jet.glb")
		return
	for i in range(max_enemies):
		_spawn_enemy(i)

func _spawn_enemy(slot: int) -> void:
	var root := Node3D.new()
	root.name = "EnemyJet_%d" % slot
	add_child(root)

	var model := _enemy_scene.instantiate()
	root.add_child(model)
	# GLB nose is +X, up is +Y -> rotate +90 deg Y to face Godot forward (-Z)
	model.rotation.y = PI * 0.5
	_hide_landing_nodes(model)
	_normalize_model(model, 19.6)

	var base := _player.global_position if is_instance_valid(_player) else Vector3(0, 320, 0)
	var ang := randf_range(-0.9, 0.9) + (slot * 0.55 - 0.8)
	var dist := randf_range(520.0, 980.0)
	var alt := clampf(base.y + randf_range(-40.0, 120.0), 180.0, 620.0)
	root.global_position = Vector3(base.x + sin(ang) * dist, alt, base.z - cos(ang) * dist)
	root.look_at(base, Vector3.UP)

	var smoke: GPUParticles3D = null
	if _fx:
		if _fx.has_method("create_damage_smoke"):
			smoke = _fx.call("create_damage_smoke")
			smoke.position = Vector3(0, 0.2, 7.0)
			smoke.emitting = false
			root.add_child(smoke)
		if _fx.has_method("create_afterburner_emitter"):
			for sx in [-1.1, 1.1]:
				var burner: GPUParticles3D = _fx.call("create_afterburner_emitter")
				burner.position = Vector3(sx, 0.08, 8.8)
				burner.emitting = true
				root.add_child(burner)

	_enemies.append({
		"node": root,
		"hp": 60.0,
		"max_hp": 60.0,
		"speed": randf_range(138.0, 168.0),
		"vel": -root.global_transform.basis.z * 150.0,
		"fire_cd": randf_range(0.6, 1.8),
		"evade_t": 0.0,
		"evade_dir": Vector3.UP,
		"smoke": smoke,
		"phase": randf_range(0.0, TAU),
	})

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

func _physics_process(delta: float) -> void:
	# Process respawn timers
	var next_q: Array[float] = []
	for t in _respawn_queue:
		t -= delta
		if t <= 0.0:
			_spawn_enemy(kills + _enemies.size())
		else:
			next_q.append(t)
	_respawn_queue = next_q

	if not is_instance_valid(_player): return
	var p_pos := _player.global_position
	var p_fwd := -_player.global_transform.basis.z.normalized()

	for e in _enemies:
		var n: Node3D = e.node
		if not is_instance_valid(n): continue
		var pos := n.global_position
		var to_player := p_pos - pos
		var dist := to_player.length()
		e.phase += delta * 0.7

		var target := p_pos - p_fwd * 40.0 + Vector3(sin(e.phase) * 35.0, cos(e.phase * 1.3) * 20.0, 0.0)
		if e.evade_t > 0.0:
			e.evade_t -= delta
			target = pos + e.evade_dir * 320.0
		elif dist < 135.0:
			e.evade_t = 2.4
			var side := 1.0 if (int(e.phase * 10.0) % 2 == 0) else -1.0
			e.evade_dir = (n.global_transform.basis.x * side + Vector3.UP * 0.45).normalized()

		if pos.y < 85.0:
			target.y = pos.y + 180.0

		var desired_dir := (target - pos).normalized()
		var cur_fwd := -n.global_transform.basis.z.normalized()
		var new_fwd := cur_fwd.slerp(desired_dir, clampf(delta * 1.35, 0.0, 1.0)).normalized()

		# Bank naturally into the turn
		var turn_right := cur_fwd.cross(desired_dir).y
		var bank_up := (Vector3.UP + cur_fwd.cross(Vector3.UP) * clampf(-turn_right * 2.2, -1.2, 1.2)).normalized()
		if absf(new_fwd.dot(bank_up)) > 0.98:
			bank_up = Vector3.RIGHT
		n.look_at(pos + new_fwd * 25.0, bank_up)

		var spd: float = e.speed
		if dist > 750.0: spd *= 1.18
		e.vel = new_fwd * spd
		n.global_position = pos + e.vel * delta

		# Fire cannon bursts when aligned behind player
		e.fire_cd -= delta
		if e.evade_t <= 0.0 and dist < 620.0 and dist > 110.0 and _player.get("alive"):
			var aim_dot := new_fwd.dot(to_player.normalized())
			if aim_dot > 0.945 and e.fire_cd <= 0.0 and _fx and _fx.has_method("fire_cannon"):
				e.fire_cd = randf_range(0.24, 0.48)
				var muzzle := n.global_position + new_fwd * 9.0
				_fx.call("fire_cannon", muzzle, to_player.normalized(), e.vel, false)

func check_bullet_hit(p0: Vector3, p1: Vector3, radius: float) -> bool:
	for i in range(_enemies.size() - 1, -1, -1):
		var e := _enemies[i]
		var n: Node3D = e.node
		if not is_instance_valid(n): continue
		var cp := Geometry3D.get_closest_point_to_segment(n.global_position, p0, p1)
		if cp.distance_to(n.global_position) <= radius:
			e.hp -= 12.0
			e.evade_t = 1.6
			e.evade_dir = (Vector3.UP * 0.6 + n.global_transform.basis.x * (1.0 if randf() > 0.5 else -1.0)).normalized()
			if e.smoke and e.hp < e.max_hp * 0.6:
				(e.smoke as GPUParticles3D).emitting = true
			if e.hp <= 0.0:
				if _fx and _fx.has_method("spawn_explosion"):
					_fx.call("spawn_explosion", n.global_position, 1.55)
				n.queue_free()
				_enemies.remove_at(i)
				kills += 1
				kill_count_changed.emit(kills)
				_respawn_queue.append(3.2)
			return true
	return false

func get_targets_data() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e in _enemies:
		var n: Node3D = e.node
		if not is_instance_valid(n): continue
		out.append({
			"pos": n.global_position,
			"vel": e.vel,
			"hp_ratio": clampf(e.hp / e.max_hp, 0.0, 1.0),
		})
	return out
