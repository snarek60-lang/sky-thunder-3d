extends Node3D

## Weapons & VFX manager: glowing elongated ribbon tracers (no Box/Sphere/Cylinder),
## GPUParticles3D with soft alpha texture for afterburners, contrails, smoke, and explosions.

signal hit_confirmed(is_player_shot: bool)

var _soft_tex: Texture2D
var _tracer_mesh: ArrayMesh
var _tracer_mat_player: StandardMaterial3D
var _tracer_mat_enemy: StandardMaterial3D

var _projectiles: Array[Dictionary] = []
var _enemy_mgr: Node
var _player: Node3D

const TRACER_SPEED := 920.0
const TRACER_LIFE := 1.65

func _ready() -> void:
	_soft_tex = load("res://assets/textures/soft_particle.png") as Texture2D
	_enemy_mgr = get_node_or_null("../EnemyManager")
	_player = get_node_or_null("../PlayerJet")
	_tracer_mesh = _build_tracer_ribbon_mesh(0.45, 11.5)

	_tracer_mat_player = _make_tracer_mat(Color(3.6, 2.3, 0.85, 1.0))
	_tracer_mat_enemy = _make_tracer_mat(Color(3.4, 0.95, 0.45, 1.0))

func _build_tracer_ribbon_mesh(half_w: float, length: float) -> ArrayMesh:
	# Crossed glowing quads along -Z so tracer stays visible from every angle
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

	_projectiles.append({
		"node": mi,
		"pos": origin,
		"vel": vel,
		"life": TRACER_LIFE,
		"from_player": from_player,
	})

func _process(delta: float) -> void:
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

func _make_particle_quad(size: float, additive: bool) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if additive else BaseMaterial3D.BLEND_MODE_MIX
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.billboard_keep_scale = true
	m.vertex_color_use_as_albedo = true
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	if _soft_tex: m.albedo_texture = _soft_tex
	q.material = m
	return q

func create_afterburner_emitter() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 24
	p.lifetime = 0.16
	p.local_coords = true
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3(0, 0, 1)
	pm.spread = 8.0
	pm.initial_velocity_min = 24.0
	pm.initial_velocity_max = 38.0
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.7
	pm.scale_max = 1.55
	var grad := Gradient.new()
	grad.set_color(0, Color(1.4, 2.2, 3.4, 0.95))
	grad.add_point(0.32, Color(3.2, 1.55, 0.42, 0.88))
	grad.set_color(1, Color(1.4, 0.35, 0.1, 0.0))
	var gt := GradientTexture1D.new(); gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	p.draw_pass_1 = _make_particle_quad(2.3, true)
	return p

func create_contrail_emitter() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 42
	p.lifetime = 1.15
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3.ZERO
	pm.initial_velocity_min = 0.0
	pm.initial_velocity_max = 1.2
	pm.scale_min = 0.6
	pm.scale_max = 1.8
	var grad := Gradient.new()
	grad.set_color(0, Color(1.0, 0.96, 0.92, 0.42))
	grad.set_color(1, Color(0.95, 0.85, 0.80, 0.0))
	var gt := GradientTexture1D.new(); gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	p.draw_pass_1 = _make_particle_quad(1.4, false)
	return p

func create_damage_smoke() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = 36
	p.lifetime = 1.4
	p.local_coords = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var pm := ParticleProcessMaterial.new()
	pm.gravity = Vector3(0, 2.5, 0)
	pm.spread = 22.0
	pm.initial_velocity_min = 2.0
	pm.initial_velocity_max = 7.0
	pm.scale_min = 1.4
	pm.scale_max = 4.2
	var grad := Gradient.new()
	grad.set_color(0, Color(0.18, 0.14, 0.12, 0.72))
	grad.add_point(0.25, Color(0.12, 0.11, 0.12, 0.55))
	grad.set_color(1, Color(0.08, 0.08, 0.09, 0.0))
	var gt := GradientTexture1D.new(); gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	p.draw_pass_1 = _make_particle_quad(3.2, false)
	return p

func spawn_hit_flash(pos: Vector3) -> void:
	var p := GPUParticles3D.new()
	p.amount = 10; p.lifetime = 0.25; p.one_shot = true; p.explosiveness = 1.0
	var pm := ParticleProcessMaterial.new()
	pm.spread = 180.0
	pm.initial_velocity_min = 16.0; pm.initial_velocity_max = 45.0
	pm.gravity = Vector3.ZERO
	var grad := Gradient.new()
	grad.set_color(0, Color(4.0, 2.5, 0.8, 1.0))
	grad.set_color(1, Color(1.5, 0.35, 0.05, 0.0))
	var gt := GradientTexture1D.new(); gt.gradient = grad
	pm.color_ramp = gt
	p.process_material = pm
	p.draw_pass_1 = _make_particle_quad(2.8, true)
	add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(0.6).timeout.connect(p.queue_free)

func spawn_explosion(pos: Vector3, scale_mult: float = 1.0) -> void:
	var fire := GPUParticles3D.new()
	fire.amount = 28; fire.lifetime = 0.75; fire.one_shot = true; fire.explosiveness = 0.96
	var fpm := ParticleProcessMaterial.new()
	fpm.spread = 180.0
	fpm.initial_velocity_min = 12.0 * scale_mult
	fpm.initial_velocity_max = 48.0 * scale_mult
	fpm.damping_min = 12.0; fpm.damping_max = 22.0
	fpm.gravity = Vector3(0, 6.0, 0)
	var fg := Gradient.new()
	fg.set_color(0, Color(4.2, 2.8, 1.2, 1.0))
	fg.add_point(0.35, Color(3.2, 1.0, 0.18, 0.9))
	fg.set_color(1, Color(0.6, 0.12, 0.04, 0.0))
	var fgt := GradientTexture1D.new(); fgt.gradient = fg
	fpm.color_ramp = fgt
	fire.process_material = fpm
	fire.draw_pass_1 = _make_particle_quad(12.0 * scale_mult, true)
	add_child(fire)
	fire.global_position = pos
	fire.emitting = true

	var smoke := create_damage_smoke()
	smoke.amount = 22; smoke.lifetime = 2.1; smoke.one_shot = true; smoke.explosiveness = 0.9
	smoke.draw_pass_1 = _make_particle_quad(15.0 * scale_mult, false)
	add_child(smoke)
	smoke.global_position = pos
	smoke.emitting = true
	get_tree().create_timer(2.6).timeout.connect(func():
		if is_instance_valid(fire): fire.queue_free()
		if is_instance_valid(smoke): smoke.queue_free()
	)
