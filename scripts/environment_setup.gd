extends Node3D

## Builds sunset HDRI sky, ACES WorldEnvironment, sun light,
## PBR rocky islands (ArrayMesh heightfield), and layered cloud puffs.

@export var sun_direction_deg: Vector3 = Vector3(-13.0, 148.0, 0.0)
@export var horizon_fog_color: Color = Color(0.84, 0.56, 0.44, 1.0)

var sun_light: DirectionalLight3D

func _ready() -> void:
	_setup_world_environment()
	_setup_sun_light()
	_build_pbr_islands()
	_build_cloud_layer()

func _setup_world_environment() -> void:
	var we := get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we == null:
		we = WorldEnvironment.new()
		we.name = "WorldEnvironment"
		add_child(we)

	var env := Environment.new()
	var hdri := load("res://assets/hdri/sky_sunset.hdr") as Texture2D
	if hdri != null:
		var sky_mat := PanoramaSkyMaterial.new()
		sky_mat.panorama = hdri
		sky_mat.energy_multiplier = 1.15
		var sky := Sky.new()
		sky.sky_material = sky_mat
		sky.radiance_size = Sky.RADIANCE_SIZE_512
		env.sky = sky
		env.background_mode = Environment.BG_SKY
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		env.ambient_light_sky_contribution = 0.85
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = horizon_fog_color

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.02
	env.tonemap_white = 6.0

	env.glow_enabled = true
	env.glow_normalized = true
	env.glow_intensity = 0.42
	env.glow_strength = 0.85
	env.glow_bloom = 0.16
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT

	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = horizon_fog_color
	env.fog_light_energy = 0.85
	env.fog_sun_scatter = 0.35
	env.fog_density = 0.00022
	env.fog_aerial_perspective = 0.5
	env.fog_sky_affect = 0.10

	env.adjustment_enabled = true
	env.adjustment_contrast = 1.08
	env.adjustment_saturation = 1.12
	we.environment = env

func _setup_sun_light() -> void:
	sun_light = get_node_or_null("SunLight") as DirectionalLight3D
	if sun_light == null:
		sun_light = DirectionalLight3D.new()
		sun_light.name = "SunLight"
		add_child(sun_light)
	sun_light.rotation_degrees = sun_direction_deg
	sun_light.light_color = Color(1.0, 0.72, 0.45)
	sun_light.light_energy = 2.6
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun_light.directional_shadow_max_distance = 320.0
	sun_light.shadow_bias = 0.05
	sun_light.shadow_normal_bias = 1.5

func get_sun_forward() -> Vector3:
	if sun_light:
		return -sun_light.global_transform.basis.z.normalized()
	return Vector3(-0.5, -0.22, -0.83).normalized()

func _build_pbr_islands() -> void:
	var mat := StandardMaterial3D.new()
	var albedo := load("res://assets/textures/island_albedo.jpg") as Texture2D
	var normal := load("res://assets/textures/island_normal.jpg") as Texture2D
	var rough := load("res://assets/textures/island_roughness.jpg") as Texture2D
	if albedo: mat.albedo_texture = albedo
	if normal:
		mat.normal_enabled = true
		mat.normal_texture = normal
		mat.normal_scale = 1.35
	if rough: mat.roughness_texture = rough
	mat.roughness = 0.92
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.018, 0.018, 0.018)

	var specs := [
		[Vector3(-900, -12, -1600), 420.0, 185.0, 11],
		[Vector3(1150, -10, -2100), 520.0, 240.0, 23],
		[Vector3(1650, -14, -400), 340.0, 130.0, 37],
		[Vector3(-1750, -12, 650), 460.0, 195.0, 51],
		[Vector3(250, -10, 1950), 580.0, 220.0, 67],
		[Vector3(-1250, -10, -2900), 640.0, 290.0, 89],
	]
	for s in specs:
		var mi := MeshInstance3D.new()
		mi.mesh = _gen_island_mesh(s[1], s[2], s[3], 36)
		mi.material_override = mat
		mi.position = s[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)

func _gen_island_mesh(radius: float, peak_h: float, seed_val: int, grid: int) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 4
	noise.frequency = 0.0042

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half := radius
	var step := (radius * 2.0) / float(grid)
	var pts: Array[Vector3] = []
	pts.resize((grid + 1) * (grid + 1))

	for iz in range(grid + 1):
		for ix in range(grid + 1):
			var x := -half + ix * step
			var z := -half + iz * step
			var d := Vector2(x, z).length() / radius
			var falloff := clampf(1.0 - d, 0.0, 1.0)
			falloff = falloff * falloff * (3.0 - 2.0 * falloff)
			var n := (noise.get_noise_2d(x, z) * 0.5 + 0.5)
			var ridge := 1.0 - absf(noise.get_noise_2d(x * 1.7 + 90.0, z * 1.7 - 40.0))
			var h := (n * 0.55 + ridge * 0.45) * falloff * peak_h - 6.0 * (1.0 - falloff)
			pts[iz * (grid + 1) + ix] = Vector3(x, h, z)

	var stride := grid + 1
	for iz in range(grid):
		for ix in range(grid):
			var a := pts[iz * stride + ix]
			var b := pts[iz * stride + ix + 1]
			var c := pts[(iz + 1) * stride + ix]
			var d := pts[(iz + 1) * stride + ix + 1]
			st.add_vertex(a); st.add_vertex(b); st.add_vertex(c)
			st.add_vertex(b); st.add_vertex(d); st.add_vertex(c)

	st.generate_normals()
	return st.commit()

func _build_cloud_layer() -> void:
	var tex := load("res://assets/textures/cloud_puff.png") as Texture2D
	if tex == null: return
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.albedo_color = Color(1.0, 0.84, 0.72, 0.62)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.no_depth_test = false

	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.material = mat
	mm.mesh = quad
	var count := 68
	mm.instance_count = count
	mat.vertex_color_use_as_albedo = true

	for i in range(count):
		var ang := rng.randf_range(0.0, TAU)
		var dist := rng.randf_range(650.0, 3200.0)
		var alt := rng.randf_range(460.0, 920.0)
		var sx := rng.randf_range(340.0, 760.0)
		var sy := sx * rng.randf_range(0.32, 0.48)
		var t := Transform3D(Basis().scaled(Vector3(sx, sy, 1.0)), Vector3(cos(ang) * dist, alt, sin(ang) * dist))
		mm.set_instance_transform(i, t)
		var warm := rng.randf_range(0.75, 1.0)
		mm.set_instance_color(i, Color(warm, warm * 0.82, warm * 0.74, rng.randf_range(0.35, 0.65)))

	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
