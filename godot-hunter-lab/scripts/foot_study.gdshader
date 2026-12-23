shader_type spatial;
render_mode ambient_light_disabled;

// The training grid uses a very bright, cool sun. Keep its shadows, but give
// the study its own broad warm key and soft fill, without relighting the player.
uniform sampler2D pigment : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D finish : hint_default_white, filter_linear_mipmap_anisotropic;
uniform float roughness = 1.0;
uniform float bump = 1.0;
uniform bool nail = false;
uniform bool jewelry = false;
uniform vec4 tint : source_color = vec4(1.0);
varying float height;

void vertex() {
	height = VERTEX.y;
}

void fragment() {
	vec3 base = texture(pigment, UV).rgb * tint.rgb;
	if (nail) {
		base = mix(COLOR.rgb, sqrt(COLOR.rgb), 0.72);
	}
	ALBEDO = base * mix(vec3(0.68, 0.53, 0.50), vec3(1.0), smoothstep(0.0, 0.019, height));
	NORMAL_MAP = texture(relief, UV).rgb;
	NORMAL_MAP_DEPTH = bump;
	ROUGHNESS = clamp(texture(finish, UV).g * roughness, 0.19, 1.0);
}

void light() {
	vec3 key = normalize(mat3(VIEW_MATRIX) * vec3(0.92, 0.43, -0.29));
	float wrap = smoothstep(-0.30, 0.98, dot(NORMAL, key));
	vec3 studio = mix(vec3(0.21, 0.17, 0.18), vec3(0.85, 0.79, 0.80), wrap);
	float sun = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	if (jewelry) {
		studio = mix(vec3(0.36, 0.32, 0.35), vec3(0.92, 0.90, 0.90), wrap);
	}
	DIFFUSE_LIGHT += studio + sun * 0.035;
	float gloss = pow(max(dot(NORMAL, normalize(key + VIEW)), 0.0), mix(180.0, 16.0, ROUGHNESS));
	if (jewelry) {
		float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		SPECULAR_LIGHT += vec3(1.0, 0.96, 0.93) * (gloss * 1.3 + rim * 0.24);
	} else {
		SPECULAR_LIGHT += vec3(1.0, 0.94, 0.90) * gloss * (1.0 - ROUGHNESS) * (nail ? 0.62 : 0.20);
	}
}
