shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

uniform sampler2D cutout : hint_default_white, filter_nearest;
uniform vec4 glow_color : source_color;
uniform float glow_energy = 0.0;

void fragment() {
	// The armor is two-sided and alpha-scissored. The gel has no cutout.
	float facing = clamp(abs(dot(normalize(NORMAL), VIEW)), 0.0, 1.0);
	float rim = 1.0 - facing;
	ALBEDO = glow_color.rgb * (glow_energy * rim * rim);
	ALPHA = glow_color.a * step(0.5, texture(cutout, UV).a);
}
