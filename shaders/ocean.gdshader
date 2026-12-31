shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, unshaded;

uniform sampler2D water_normal_map : hint_normal, repeat_enable, filter_linear_mipmap;
uniform vec3 deep_color : source_color = vec3(0.015, 0.052, 0.092);
uniform vec3 shallow_color : source_color = vec3(0.045, 0.165, 0.220);
uniform vec3 sky_horizon_color : source_color = vec3(0.96, 0.56, 0.36);
uniform vec3 sky_zenith_color : source_color = vec3(0.18, 0.25, 0.44);
uniform vec3 fog_color : source_color = vec3(0.84, 0.56, 0.44);
uniform vec3 sun_dir = vec3(-0.49, 0.22, -0.84);
uniform vec3 sun_color : source_color = vec3(1.0, 0.72, 0.42);
uniform float fog_distance = 5600.0;
uniform float wave_scale_1 = 0.0038;
uniform float wave_scale_2 = 0.0110;
uniform vec2 scroll_dir_1 = vec2(0.014, 0.008);
uniform vec2 scroll_dir_2 = vec2(-0.011, 0.017);
uniform float normal_strength = 0.65;

varying vec3 v_world_pos;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float swell = sin(wp.x * 0.011 + TIME * 0.65) * cos(wp.z * 0.009 + TIME * 0.52) * 1.15;
	swell += sin((wp.x + wp.z) * 0.0065 - TIME * 0.42) * 0.65;
	VERTEX.y += swell;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 view_vec = CAMERA_POSITION_WORLD - v_world_pos;
	float dist = length(view_vec);
	vec3 V = view_vec / max(dist, 0.001);

	vec2 uv1 = v_world_pos.xz * wave_scale_1 + scroll_dir_1 * TIME;
	vec2 uv2 = v_world_pos.xz * wave_scale_2 + scroll_dir_2 * TIME;

	vec3 n1 = texture(water_normal_map, uv1).rgb * 2.0 - 1.0;
	vec3 n2 = texture(water_normal_map, uv2).rgb * 2.0 - 1.0;
	vec2 n_xy = (n1.xy + n2.xy) * normal_strength;

	// Damp micro-ripples in the far distance to keep 120Hz mobile rendering clean
	float dist_damp = 1.0 - smoothstep(250.0, 2800.0, dist);
	n_xy *= mix(0.28, 1.0, dist_damp);

	vec3 N = normalize(vec3(n_xy.x, 1.0, n_xy.y));
	float NdotV = clamp(dot(N, V), 0.0, 1.0);

	// Schlick Fresnel reflection of sunset sky gradient
	float fresnel = 0.04 + 0.96 * pow(1.0 - NdotV, 4.2);
	vec3 R = reflect(-V, N);
	float sky_up = clamp(R.y, 0.0, 1.0);
	vec3 sky_refl = mix(sky_horizon_color, sky_zenith_color, pow(sky_up, 0.48));

	// Sun reflection path (dual lobe: broad golden sheen + tight sparkling core)
	vec3 L = normalize(sun_dir);
	vec3 H = normalize(L + V);
	float NdotH = clamp(dot(N, H), 0.0, 1.0);
	float sun_broad = pow(NdotH, 42.0) * 0.55;
	float sun_core = pow(NdotH, 320.0) * 3.8;
	vec3 sun_spec = sun_color * (sun_broad + sun_core) * smoothstep(-0.05, 0.12, L.y);

	// Forward sun scatter inside wave crests
	float scatter = pow(clamp(dot(-V, L), 0.0, 1.0), 3.0) * (1.0 - NdotV) * 0.45;
	vec3 water_body = mix(deep_color, shallow_color, clamp(0.18 + scatter, 0.0, 1.0));
	vec3 color = mix(water_body, sky_refl, fresnel) + sun_spec;

	// Smooth horizon fog fade into sunset sky
	float fog_factor = smoothstep(550.0, fog_distance, dist);
	fog_factor = fog_factor * fog_factor;
	color = mix(color, fog_color, fog_factor);

	ALBEDO = color;
	ROUGHNESS = 0.10;
	METALLIC = 0.15;
	SPECULAR = 0.65;
	NORMAL_MAP = vec3(0.5, 0.5, 1.0);
}
