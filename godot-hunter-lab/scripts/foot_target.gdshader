shader_type spatial;
render_mode unshaded;

uniform bool hit = false;
uniform vec3 shade : source_color = vec3(0.60, 0.34, 0.33);
uniform vec3 porcelain : source_color = vec3(1.0, 0.82, 0.72);
varying vec3 point;
varying vec3 facing;

void vertex() {
	point = VERTEX;
	facing = MODEL_NORMAL_MATRIX * NORMAL;
}

void fragment() {
	vec3 n = normalize(facing);
	float key = dot(n, normalize(vec3(0.4, 0.9, -0.5)));
	float wrap = smoothstep(-0.65, 1.0, key);
	vec3 color = mix(shade, porcelain, 0.72 * wrap + 0.24 * smoothstep(0.12, 0.22, key));
	float blush = smoothstep(0.115, 0.172, point.z) + 1.0 - smoothstep(-0.04, -0.02, point.z);
	color *= mix(vec3(1.0), vec3(1.0, 0.79, 0.81), blush);
	color *= 0.78 + 0.22 * smoothstep(0.0, 0.013, point.y);
	color += vec3(0.11, 0.085, 0.055) * pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 3.0);
	ALBEDO = hit ? mix(color, vec3(1.0, 0.38, 0.18), 0.46) : color;
}
