extends Node3D

const TINT := [Color("ffdf36"), Color("ff8519"), Color("ff293b")]
const MAX_RAYS := 12
const AURA_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform float ring_radius;
uniform vec4 ring_color : source_color;
uniform float pulse_phase = 1.0;
uniform float pulse_power;
uniform vec4 pulse_color : source_color;

varying vec4 ink;
varying float flank;
varying float heat;
varying vec2 projected;

vec2 across(vec3 direction) {
	return vec2(-direction.y, direction.x) / max(length(direction.xy), 0.001);
}

void vertex() {
	float u = VERTEX.x;
	float side = VERTEX.y;
	float strip = VERTEX.z;
	float taper = 4.0 * u * (1.0 - u);
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	vec3 offset = vec3(0.0);
	flank = side;
	ink = vec4(0.0);
	heat = 0.0;

	if (strip < 3.0) {
		// Three tapered sweeps in the world XZ plane. Only the width faces the eye.
		if (ring_radius > 0.0) {
			float a = 2.094395 * strip + 1.98 * u - 1.2 * ring_radius;
			vec3 radial = vec3(cos(a), 0.0, sin(a));
			vec3 tangent = mat3(VIEW_MATRIX) * vec3(-radial.z, 0.0, radial.x);
			offset = mat3(VIEW_MATRIX) * (ring_radius * radial + vec3(0.0, -0.13 + 0.09 * u, 0.0));
			offset.xy += across(tangent) * side * taper * (0.014 + 0.016 * ring_color.a);
			ink = ring_color;
			heat = u * ring_color.a;
		}
	} else if (pulse_phase < 1.0) {
		float t = pulse_phase;
		float power = pulse_power;
		ink = pulse_color;
		if (strip < 5.0) {
			// Short vertical arm, longer horizontal needle, both depth tested at the chest.
			bool upright = strip == 4.0;
			vec2 axis = upright ? vec2(0.0, 1.0) : vec2(1.0, 0.0);
			float flash = 1.0 - smoothstep(0.11, 0.46, t);
			float span = (upright ? 0.41 : 0.96) * (0.70 + 0.35 * power);
			float x = (2.0 * u - 1.0) * span * (1.15 - 0.15 * flash);
			float width = (upright ? 0.033 : 0.047) * (0.8 + 0.4 * power);
			offset.xy = axis * x + vec2(-axis.y, axis.x) * side * width * taper * taper * flash;
			offset -= center * (0.43 / max(length(center), 0.001));
			ink.a = flash * (0.79 + 0.21 * power);
			heat = (0.42 + 0.58 * power) * flash;
		} else {
			// Fixed directions in 3D, with staggered distances and lifetimes.
			float i = strip - 5.0;
			float a = 2.399963 * i;
			float slope = fract(0.414214 * i + 0.24) * 1.18 - 0.69;
			vec3 ray = mat3(VIEW_MATRIX) * normalize(vec3(cos(a), slope, sin(a)));
			float speed = 0.74 + 0.26 * fract(0.754878 * i + 0.45);
			float life = min(1.0, t * (1.0 + 0.46 * fract(i * 0.56984)));
			float travel = 1.0 - (1.0 - life) * (1.0 - life);
			float tip = 0.59 + 0.25 * power + 0.66 * travel;
			float trail = (0.39 + 0.16 * power) * (1.0 - 0.86 * travel);
			offset = ray * speed * (tip - trail * (1.0 - u));
			offset.xy += across(ray) * side * taper * (0.016 + 0.011 * power) * (1.0 - 0.55 * life);
			ink.a = (0.48 + 0.44 * u) * (1.0 - smoothstep(0.23, 1.0, life));
			heat = u * (0.26 + 0.74 * power) * (1.0 - life);
			if (i >= 6.0 + 6.0 * power) {
				ink.a = 0.0;
			}
		}
	}
	projected = offset.xy;
	VERTEX = center + offset;
}

void fragment() {
	float edge = abs(flank);
	float core = 1.0 - smoothstep(0.08, 0.53, edge);
	float face = smoothstep(0.15, 0.36, projected.y) * (1.0 - smoothstep(0.16, 0.43, abs(projected.x)));
	ALBEDO = mix(ink.rgb, vec3(1.0, 0.99, 0.93), core * heat);
	ALPHA = ink.a * (1.0 - smoothstep(0.48, 1.0, edge)) * (1.0 - face);
}
"""

var _material := ShaderMaterial.new()
var _phase := 1.0
var _duration := 0.0
var _outgoing := Color.TRANSPARENT

func _init() -> void:
	top_level = true
	var shader := Shader.new()
	shader.code = AURA_SHADER
	_material.shader = shader
	_material.render_priority = -4
	var display := MeshInstance3D.new()
	display.mesh = _build_ribbons()
	display.material_override = _material
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(display)
	clear()

func _build_ribbons() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for strip in range(5 + MAX_RAYS):
		var segments := 16 if strip < 3 else 8 if strip < 5 else 4
		for step in range(segments + 1):
			var u := float(step) / segments
			var start := vertices.size()
			vertices.append(Vector3(u, -1, strip))
			vertices.append(Vector3(u, 1, strip))
			if step < segments:
				indices.append_array(PackedInt32Array([start, start + 1, start + 2,
					start + 2, start + 1, start + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# Bounds in meters, not the (progress, side, strip) vertex parameters.
	mesh.custom_aabb = AABB(Vector3.ONE * -1.6, Vector3.ONE * 3.2)
	return mesh

func pulse(tier: int, tint := Color.TRANSPARENT) -> void:
	if tier < 1 or tier > 3:
		return
	var power := (tier - 1) * 0.5
	_duration = 0.20 + 0.06 * power
	_phase = 0.0
	_material.set_shader_parameter(&"ring_radius", 0.0)
	_outgoing = tint
	_material.set_shader_parameter(&"pulse_color", tint if tint.a > 0 else TINT[tier - 1])
	_material.set_shader_parameter(&"pulse_power", power)
	_material.set_shader_parameter(&"pulse_phase", _phase)
	visible = true

func advance(delta: float, center: Vector3, next_tier: int, anticipation: float, tint := Color.TRANSPARENT) -> void:
	position = center
	# The caller owns the last 150 ms; only the outgoing pulse has a local clock.
	var gather := clampf(anticipation, 0.0, 1.0) if next_tier >= 1 and next_tier <= 3 else 0.0
	if not visible and gather == 0.0:
		return
	var radius := 0.0
	if gather > 0.0:
		var color: Color = tint if tint.a > 0 else TINT[next_tier - 1]
		color.a = (0.55 + 0.14 * next_tier) * smoothstep(0.0, 0.32, gather)
		radius = lerpf(0.91 + 0.08 * next_tier, 0.31, gather * (0.55 + 0.45 * gather))
		_material.set_shader_parameter(&"ring_color", color)
	if _phase < 1.0:
		_phase += maxf(0.0, delta) / _duration
		if _phase >= 1.0 or is_equal_approx(_phase, 1.0):
			_phase = 1.0
		_material.set_shader_parameter(&"pulse_phase", _phase)
		if gather == 0 and _outgoing.a > 0 and _phase < 1.0:
			var ring := _outgoing
			ring.a *= 1.0 - _phase
			radius = lerpf(0.31, 1.34, 1.0 - pow(1.0 - _phase, 2.0))
			_material.set_shader_parameter(&"ring_color", ring)
	_material.set_shader_parameter(&"ring_radius", radius)
	visible = gather > 0.0 or _phase < 1.0

func clear() -> void:
	_phase = 1.0
	_material.set_shader_parameter(&"pulse_phase", _phase)
	_material.set_shader_parameter(&"ring_radius", 0.0)
	visible = false
