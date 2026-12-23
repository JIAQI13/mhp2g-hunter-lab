shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 fabric : source_color = vec3(0.052, 0.147, 0.229);
uniform vec3 binding : source_color = vec3(0.023, 0.068, 0.129);
uniform vec3 piping : source_color = vec3(0.245, 0.867, 0.790);

float inside(float d) {
	float aa = max(0.0001, 0.5 * fwidth(d));
	return 1.0 - smoothstep(-aa, aa, d);
}

void fragment() {
	// Both distances are in metres, measured in the unposed pattern.
	float waist = UV2.x;
	float opening = UV2.y;
	float band = max(inside(waist - 0.016), inside(opening - 0.006));
	float stripe = inside(abs(waist - 0.010) - 0.0018);
	float trim = inside(abs(opening - 0.004) - 0.0008);
	float side = smoothstep(0.045, 0.13, abs(UV.x));
	vec3 dye = mix(fabric, fabric * vec3(0.8, 1.65, 1.45), side);
	dye = mix(dye, binding, band);
	ALBEDO = mix(dye, piping, max(stripe, 0.56 * trim));
	ROUGHNESS = mix(0.47, 0.67, band);
	SPECULAR = 0.30;
}
