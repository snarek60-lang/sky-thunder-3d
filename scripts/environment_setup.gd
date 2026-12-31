extends Node3D

## Builds saturated orange-blue sunset HDRI sky (zero white washout), ACES env,
## darker volcanic PBR islands with gentle ridges, and clamped distant cloud puffs.

@export var sun_direction_deg: Vector3 = Vector3(-11.0, 148.0, 0.0)
@export var horizon_fog_color: Color = Color(0.36, 0.40, 0.54, 1.0)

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
		sky_mat.energy_multiplier = 0.58
		var sky := Sky.new()
		sky.sky_material = sky_mat
		sky.radiance_size = Sky.RADIANCE_SIZE_512
		env.sky = sky
		env.background_mode = Environment.BG_SKY
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
		env.ambient_light_sky_contribution = 0.62
		env.background_energy_multiplier = 0.68
	else:
		env.background_mode = Environment.BG_COLOR
		env.background_color = horizon_fog_color

	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.82
	env.tonemap_white = 7.5

	env.glow_enabled = true
	env.glow_normalized = true
	env.glow_intensity = 0.22
	env.glow_strength = 0.68
	env.glow_bloom = 0.04
	env.glow_hdr_threshold = 1.65
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE

	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	env.fog_light_color = horizon_fog_color
	env.fog_light_energy = 0.52
	env.fog_sun_scatter = 0.22
	env.fog_density = 0.00024
	env.fog_aerial_perspective = 0.45
	env.fog_sky_affect = 0.04

	env.adjustment_enabled = true
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 1.16
	we.environment = env

func _setup_sun_light() -> void:
	sun_light = get_node_or_null("SunLight") as DirectionalLight3D
	if sun_light == null:
		sun_light = DirectionalLight3D.new()
		sun_light.name = "SunLight"
		add_child(sun_light)
	sun_light.rotation_degrees = sun_direction_deg
	sun_light.light_color = Color(1.0, 0.60, 0.32)
	sun_light.light_energy = 1.85
	sun_light.shadow_enabled = true
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun_light.directional_shadow_max_distance = 280.0
	sun_light.shadow_bias = 0.05
	sun_light.shadow_normal_bias = 1.5

func get_sun_forward() -> Vector3:
	if sun_light:
		return -sun_light.global_transform.basis.z.normalized()
	return Vector3(-0.5, -0.2, -0.84).normalized()

func _build_pbr_islands() -> void:
	var mat := StandardMaterial3D.new()
	var albedo := load("res://assets/textures/island_albedo.jpg") as Texture2D
	var normal := load("res://assets/textures/island_normal.jpg") as Texture2D
	var rough := load("res://assets/textures/island_roughness.jpg") as Texture2D
	if albedo: mat.albedo_texture = albedo
	mat.albedo_color = Color(0.36, 0.38, 0.44)
	if normal:
		mat.normal_enabled = true
		mat.normal_texture = normal
		mat.normal_scale = 2.0
	if rough: mat.roughness_texture = rough
	mat.roughness = 0.96
	mat.uv1_triplanar = true
	mat.uv1_scale = Vector3(0.052, 0.052, 0.052)

	var specs := [
		[Vector3(-1150, -14, -1850), 760.0, 125.0, 11],
		[Vector3(1350, -12, -2350), 920.0, 155.0, 23],
		[Vector3(1950, -14, -650), 680.0, 98.0, 37],
		[Vector3(-1950, -12, 850), 780.0, 118.0, 51],
		[Vector3(350, -12, 2250), 860.0, 132.0, 67],
		[Vector3(-1450, -12, -3250), 980.0, 168.0, 89],
	]
	for s in specs:
		var mi := MeshInstance3D.new()
		mi.mesh = _gen_island_mesh(s[1], s[2], s[3], 40)
		mi.material_override = mat
		mi.position = s[0]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)

func _gen_island_mesh(radius: float, peak_h: float, seed_val: int, grid: int) -> ArrayMesh:
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.fractal_octaves = 5
	noise.fractal_lacunarity = 2.1
	noise.frequency = 0.0028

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
			# Elongated volcanic ridge silhouette instead of round cones
			var warp := noise.get_noise_2d(x * 0.6 + 200.0, z * 0.6 - 140.0) * 0.22
			var d := Vector2(x * 0.82, z * 1.18).length() / radius + warp
			var falloff := clampf(1.0 - d, 0.0, 1.0)
			falloff = falloff * falloff * (3.0 - 2.0 * falloff)
			falloff = pow(falloff, 0.85)
			var broad := noise.get_noise_2d(x, z) * 0.5 + 0.5
			var ridge := 1.0 - absf(noise.get_noise_2d(x * 1.45 + 90.0, z * 1.45 - 40.0))
			var shape := clampf(broad * 0.62 + ridge * 0.38, 0.0, 0.92)
			# Soft plateau shoulder clamping avoids sharp peaks
			shape = shape * (1.25 - 0.32 * shape)
			var h := shape * falloff * peak_h - 8.0 * (1.0 - falloff)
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
	mat.albedo_color = Color(0.88, 0.72, 0.68, 0.52)
	mat.texture_repeat = false
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.disable_receive_shadows = true

	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.material = mat
	mm.mesh = quad
	var count := 54
	mm.instance_count = count

	for i in range(count):
		var ang := rng.randf_range(0.0, TAU)
		# Keep clouds strictly far away from spawn & low-altitude combat zone
		var dist := rng.randf_range(1050.0, 3600.0)
		var alt := rng.randf_range(620.0, 1080.0)
		var sx := rng.randf_range(380.0, 820.0)
		var sy := sx * rng.randf_range(0.24, 0.36)
		var t := Transform3D(Basis().scaled(Vector3(sx, sy, 1.0)), Vector3(cos(ang) * dist, alt, sin(ang) * dist))
		mm.set_instance_transform(i, t)
		var w := rng.randf_range(0.68, 0.94)
		mm.set_instance_color(i, Color(w, w * 0.78, w * 0.78, rng.randf_range(0.28, 0.50)))

	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
