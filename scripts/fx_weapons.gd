extends Node3D

## Weapons & VFX manager: crossed glowing ribbon tracers, compact conical
## blue-orange afterburners (zero blinding bloom), continuous ImmediateMesh
## wingtip contrail ribbons (zero bubbles), clamped non-HDR smoke & explosions.

signal hit_confirmed(is_player_shot: bool)

var _soft_tex: Texture2D
var _tracer_mesh: ArrayMesh
var _tracer_mat_player: StandardMaterial3D
var _tracer_mat_enemy: StandardMaterial3D
var _trail_mat: StandardMaterial3D

var _projectiles: Array[Dictionary] = []
var _trails: Array[Dictionary] = []
var _enemy_mgr: Node
var _player: Node3D

const TRACER_SPEED := 920.0
const TRACER_LIFE := 1.65
const TRAIL_MAX_PTS := 34

func _ready() -> void:
	_soft_tex = load("res://assets/textures/soft_particle.png") as Texture2D
	_enemy_mgr = get_node_or_null("../EnemyManager")
	_player = get_node_or_null("../PlayerJet")
	_tracer_mesh = _build_tracer_ribbon_mesh(0.32, 9.5)
	_tracer_mat_player = _make_tracer_mat(Color(2.4, 1.55, 0.55, 0.95))
	_tracer_mat_enemy = _make_tracer_mat(Color(2.2, 0.65, 0.30, 0.95))

	_trail_mat = StandardMaterial3D.new()
	_trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_trail_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_trail_mat.vertex_color_use_as_albedo = true
	_trail_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_trail_mat.disable_receive_shadows = true

func _build_tracer_ribbon_mesh(half_w: float, length: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var quads := [
		[Vector3(-half_w, 0, 0), Vector3(half_w, 0, 0), Vector3(half_w * 0.25, 0, -length), Vector3(-half_w * 0.25, 0, -length)],
		[Vector3(0, -half_w, 0), Vector3(0, half_w, 0), Vector3(0, half_w * 0.25, -length), Vector3(0, -half_w * 0.25, -length)],
	]
	for q in quads:
		st.set_uv(Vector2(0, 0)); st.add_vertex(q[0])
		st.set_uv(Vector2(1, 0)); st.add_vertex(q[1])
		st.set_uv(Vector2(1, 1)); st.add_vertex(q[2])
		st.set_uv(Vector2(0, 0)); st.add_vertex(q[0])
		st.set_uv(Vector2(1, 1)); st.add_vertex(q[2])
		st.set_uv(Vector2(0, 1)); st.add_vertex(q[3])
	return st.commit()

func _make_tracer_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_repeat = false
	m.albedo_color = col
	if _soft_tex: m.albedo_texture = _soft_tex
	m.disable_receive_shadows = true
	return m

func fire_cannon(origin: Vector3, dir: Vector3, inherit_vel: Vector3, from_player: bool) -> void:
	var spread := Vector3(randf_range(-0.008, 0.008), randf_range(-0.008, 0.008), randf_range(-0.008, 0.008))
	var d := (dir + spread).normalized()
	var vel := d * TRACER_SPEED + inherit_vel * 0.35

	var mi := MeshInstance3D.new()
	mi.mesh = _tracer_mesh
	mi.material_override = _tracer_mat_player if from_player else _tracer_mat_enemy
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = origin
	var up_ref := Vector3.RIGHT if absf(d.dot(Vector3.UP)) > 0.98 else Vector3.UP
	mi.look_at(origin + d * 10.0, up_ref)

	_projectiles.append({"node": mi, "pos": origin, "vel": vel, "life": TRACER_LIFE, "from_player": from_player})

func add_wingtip_trail(anchor: Node3D) -> Dictionary:
	var im := ImmediateMesh.new()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.material_override = _trail_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var data := {"anchor": anchor, "mesh": im, "node": mi, "pts": [] as Array[Vector3], "active": false}
	_trails.append(data)
	return data

func _process(delta: float) -> void:
	_update_projectiles(delta)
	_update_trails()

func _update_projectiles(delta: float) -> void:
	var alive_list: Array[Dictionary] = []
	for p in _projectiles:
		p.life -= delta
		var mi: MeshInstance3D = p.node
		if p.life <= 0.0 or not is_instance_valid(mi):
			if is_instance_valid(mi): mi.queue_free()
			continue
		var old_pos: Vector3 = p.pos
		var new_pos: Vector3 = old_pos + p.vel * delta
		p.pos = new_pos
		mi.global_position = new_pos

		var hit := false
		if p.from_player and _enemy_mgr and _enemy_mgr.has_method("check_bullet_hit"):
			hit = _enemy_mgr.call("check_bullet_hit", old_pos, new_pos, 18.0)
			if hit:
				hit_confirmed.emit(true)
				spawn_hit_flash(new_pos)
		elif (not p.from_player) and is_instance_valid(_player) and _player.get("alive"):
			var closest := Geometry3D.get_closest_point_to_segment(_player.global_position, old_pos, new_pos)
			if closest.distance_to(_player.global_position) < 9.5:
				hit = true
				_player.call("apply_damage", 6.5)
				spawn_hit_flash(closest)

		if hit or new_pos.y <= 0.5:
			mi.queue_free()
		else:
			alive_list.append(p)
	_projectiles = alive_list

func _update_trails() -> void:
	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if cam else Vector3.ZERO
	for t in _trails:
		var anchor: Node3D = t.anchor
		var im: ImmediateMesh = t.mesh
		if not is_instance_valid(anchor): continue
		var pts: Array[Vector3] = t.pts
		if t.active:
			var cur := anchor.global_position
			if pts.is_empty() or pts[0].distance_to(cur) > 1.2:
				pts.push_front(cur)
				if pts.size() > TRAIL_MAX_PTS:
					pts.pop_back()
		elif not pts.is_empty():
			pts.pop_back()

		im.clear_surfaces()
		if pts.size() < 2: continue
		im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		var denom := float(pts.size() - 1)
		for i in range(pts.size()):
			var k := 1.0 - float(i) / denom
			var p := pts[i]
			var seg := (pts[i - 1] - p) if i > 0 else (p - pts[i + 1])
			var to_cam := (cam_pos - p).normalized()
			var side := seg.cross(to_cam).normalized()
			if side.length_squared() < 0.01: side = Vector3.UP
			var half_w := lerpf(0.03, 0.22, k)
			var col := Color(0.92, 0.94, 0.98, 0.26 * k * k)
			im.surface_set_color(col); im.surface_add_vertex(p + side * half_w)
			im.surface_set_color(col); im.surface_add_vertex(p - side * half_w)
		im.surface_end()

func _make_particle_quad(size: float, additive: bool) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.texture_repeat = false
	m.vertex_color_use_as_albedo = true
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.disable_receive_shadows = true
	if _soft_tex: m.albedo_texture = _soft_tex
	q.material = m
	return q

func create_afterburner_emitter() -> GPUParticles3D:
	# Compact conical blue-orange exhaust flame (no giant blinding white spheres)
	var p := GPUParticles3D.new()
	p.amount = 28
	p.lifetime = 0.085
	p.local_coords = true
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, 1)
	pm.spread = 3.0
	pm.initial_velocity_min = 30.0
	pm.initial_velocity_max = 46.0
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.65
	pm.scale_max = 0.95
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.95))
	sc.add_point(Vector2(0.45, 0.58))
	sc.add_point(Vector2(1.0, 0.08))
	var sct := CurveTexture.new(); sct.curve = sc
	pm.scale_curve = sct
	var grad := Gradient.new()
	grad.set_color(0, Color(0.42, 0.95, 1.55, 0.72))
	grad.add_point(0.35, Color(1.38, 0.58, 0.16, 0.56))
	grad.set_color(1, Color(0.65, 0.16, 0.04, 0.0))
	var gt := GradientTexture1D.new(); gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	p.draw_pass_1 = _make_particle_quad(0.62, true)
	return p

func create_damage_smoke() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 36
	p.lifetime = 1.4
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0, 2.2, 0)
	pm.spread = 18.0
	pm.initial_velocity_min = 1.5
	pm.initial_velocity_max = 5.5
	pm.scale_min = 1.0
	pm.scale_max = 2.8
	var grad := Gradient.new()
	grad.set_color(0, Color(0.14, 0.12, 0.12, 0.64))
	grad.add_point(0.3, Color(0.10, 0.10, 0.11, 0.45))
	grad.set_color(1, Color(0.08, 0.08, 0.09, 0.0))
	var gt := GradientTexture1D.new(); gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	p.draw_pass_1 = _make_particle_quad(2.4, false)
	return p

func spawn_hit_flash(pos: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.amount = 8; p.lifetime = 0.22; p.one_shot = true; p.explosiveness = 1.0
	var pm := ParticleProcessMaterial.new()
	pm.spread = 180.0
	pm.initial_velocity_min = 14.0; pm.initial_velocity_max = 36.0
	pm.gravity = Vector3.ZERO
	var grad := Gradient.new()
	grad.set_color(0, Color(1.9, 1.15, 0.35, 0.9))
	grad.set_color(1, Color(0.9, 0.22, 0.04, 0.0))
	var gt := GradientTexture1D.new(); gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	p.draw_pass_1 = _make_particle_quad(1.6, true)
	add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(0.5).timeout.connect(p.queue_free)

func spawn_explosion(pos: Vector3, scale_mult: float = 1.0) -> void:
	var fire := GPUParticles3D.new()
	fire.amount = 24; fire.lifetime = 0.68; fire.one_shot = true; fire.explosiveness = 0.96
	var fpm := ParticleProcessMaterial.new()
	fpm.spread = 180.0
	fpm.initial_velocity_min = 10.0 * scale_mult
	fpm.initial_velocity_max = 38.0 * scale_mult
	fpm.damping_min = 12.0; fpm.damping_max = 22.0
	fpm.gravity = Vector3(0, 5.0, 0)
	var fg := Gradient.new()
	fg.set_color(0, Color(2.4, 1.45, 0.55, 0.95))
	fg.add_point(0.35, Color(1.85, 0.58, 0.12, 0.78))
	fg.set_color(1, Color(0.45, 0.10, 0.03, 0.0))
	var fgt := GradientTexture1D.new(); fgt.gradient = fg
	fpm.color_ramp = fgt
	fire.process_material = fpm
	fire.draw_pass_1 = _make_particle_quad(8.2 * scale_mult, true)
	add_child(fire)
	fire.global_position = pos
	fire.emitting = true

	var smoke := create_damage_smoke()
	smoke.amount = 20; smoke.lifetime = 1.9; smoke.one_shot = true; smoke.explosiveness = 0.9
	smoke.draw_pass_1 = _make_particle_quad(10.0 * scale_mult, false)
	add_child(smoke)
	smoke.global_position = pos
	smoke.emitting = true
	get_tree().create_timer(2.4).timeout.connect(func():
		if is_instance_valid(fire): fire.queue_free()
		if is_instance_valid(smoke): smoke.queue_free()
	)
