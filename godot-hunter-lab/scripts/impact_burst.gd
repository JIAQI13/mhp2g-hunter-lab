extends Node3D

const MAX_SPARKS := 24
const BURST_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, skip_vertex_transform;

uniform float phase;
uniform float power;
uniform vec3 ivory : source_color = vec3(1.0, 0.985, 0.89);
uniform vec3 champagne : source_color = vec3(1.0, 0.82, 0.48);
uniform vec3 crimson : source_color = vec3(0.97, 0.09, 0.29);

varying float flank;
varying float heat;
varying float opacity;

float ease_out(float t) {
	float left = 1.0 - clamp(t, 0.0, 1.0);
	return 1.0 - left * left * left;
}

void vertex() {
	// Each ribbon stores (distance along strip, signed side, strip number).
	float u = VERTEX.x;
	float side = VERTEX.y;
	float strip = VERTEX.z;
	float taper = 4.0 * u * (1.0 - u);
	float size = 0.65 + 0.45 * power;
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	vec3 swing = MODELVIEW_MATRIX[0].xyz;
	float projected = length(swing.xy);
	vec2 axis = projected > 0.06 ? swing.xy / projected : vec2(0.8, -0.6);
	vec2 normal = vec2(-axis.y, axis.x);
	vec3 offset = vec3(0.0);
	float fade = 0.0;
	flank = side;

	if (strip < 3.0) {
		// A bowed cutting edge, a short crossing glint and a detached back edge.
		bool glint = strip == 1.0;
		bool echo = strip == 2.0;
		float t = phase / (glint ? 0.26 : 0.48);
		float reach = mix(0.58, 1.0, ease_out(t * 2.8));
		float span = glint ? 0.76 : (echo ? 1.07 : 1.92);
		float width = glint ? 0.034 : (echo ? 0.016 : 0.061);
		vec2 blade = glint ? axis * 0.28 + normal * 0.96 : axis;
		vec2 bevel = vec2(-blade.y, blade.x);
		float x = (u - 0.38 + 0.11 * t) * span * reach;
		float bow = glint ? 0.0 : 0.055 * (taper - 0.94);
		if (echo) {
			bow -= 0.066 + 0.065 * reach * u;
		}
		float y = bow + side * width * taper * (1.0 - 0.8 * min(t, 1.0));
		offset.xy = size * (blade * x * (0.62 + 0.38 * projected) + bevel * y);
		offset.z = glint ? 0.0 : 0.32 * x * swing.z * size;
		heat = echo ? 0.15 : 1.0 - 0.45 * t;
		fade = 1.0 - smoothstep(0.18, 1.0, t);
		if (echo) {
			fade *= 0.25 + 0.68 * power;
		}
	} else if (strip < 5.0) {
		// Two unequal, open arcs rather than a complete shock ring.
		bool back = strip == 4.0;
		float t = phase / 0.65;
		float angle = back ? 2.55 + u * 1.04 : -1.28 + u * 2.06;
		float radius = (0.105 + 0.49 * ease_out(t)) * (back ? 0.76 : 1.0);
		radius += side * taper * 0.018 * (1.0 - 0.7 * min(t, 1.0));
		offset.xy = size * radius * (axis * cos(angle) + normal * sin(angle) * 0.78);
		offset.z = 0.24 * radius * cos(angle) * swing.z;
		heat = back ? 0.15 : 0.6;
		fade = (0.38 + 0.32 * power) * (1.0 - smoothstep(0.1, 1.0, t));
	} else {
		// Fixed low-discrepancy directions around local +X, biased into the cut.
		float i = strip - 5.0;
		float azimuth = i * 2.399963 + 0.7;
		float axial = 0.96 - 1.68 * fract(i * 0.414214 + 0.13);
		vec2 radial = vec2(cos(azimuth), sin(azimuth)) * sqrt(1.0 - axial * axial);
		vec3 ray = mat3(MODELVIEW_MATRIX) * vec3(axial, radial);
		float speed = 0.52 + 0.48 * fract(i * 0.754878 + 0.34);
		float life = 1.0 - 0.49 * fract(i * 0.56984);
		float t = min(phase / life, 1.0);
		float trail = (0.055 + 0.055 * power) * (1.0 - u);
		float age = max(0.0, t + 0.05 - trail);
		float travel = 0.015 + speed * (0.68 + 0.56 * power) * ease_out(age);
		offset = ray * travel - VIEW_MATRIX[1].xyz * (0.32 * age * age * life * life);
		vec2 crosswise = vec2(-ray.y, ray.x) / max(length(ray.xy), 0.001);
		offset.xy += crosswise * side * taper * (0.014 + 0.009 * power) * (1.0 - 0.48 * t);
		heat = 0.35 + 0.65 * u - 0.55 * t;
		fade = (0.36 + 0.64 * u) * (1.0 - smoothstep(0.40, 1.0, t));
		if (i >= floor(8.0 + 16.0 * power)) {
			fade = 0.0;
		}
	}
	opacity = fade * (1.0 - smoothstep(0.30, 0.57, offset.y));
	// Lift the ink slightly off the contact surface, retaining scene depth tests.
	VERTEX = center + offset - center * (0.15 / max(length(center), 0.001));
}

void fragment() {
	float edge = abs(flank);
	float rim = smoothstep(0.48, 0.83, edge);
	float core = (1.0 - smoothstep(0.12, 0.53, edge)) * smoothstep(0.15, 0.90, heat);
	vec3 metal = mix(champagne, ivory, core);
	ALBEDO = mix(metal, crimson, max(rim, 1.0 - smoothstep(0.0, 0.38, heat)));
	ALPHA = opacity * (1.0 - smoothstep(0.78, 1.0, edge));
}
"""

var _material := ShaderMaterial.new()
var _elapsed := 0.0
var _duration := 0.0


func _init() -> void:
	visible = false
	var shader := Shader.new()
	shader.code = BURST_SHADER
	_material.shader = shader
	_material.render_priority = -3 # Behind the damage label and its outline.
	var display := MeshInstance3D.new()
	display.mesh = _build_ribbons()
	display.material_override = _material
	display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(display)


func _build_ribbons() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for strip in range(5 + MAX_SPARKS):
		var segments := 16 if strip < 5 else 3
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
	# The stored vertices are strip parameters, not the animated bounds in meters.
	mesh.custom_aabb = AABB(Vector3.ONE * -1.8, Vector3.ONE * 3.6)
	return mesh


func strike(at: Vector3, direction: Vector3, strength: float) -> void:
	var power := clampf(strength, 0.0, 1.0)
	var x := direction.normalized() if direction.length_squared() > 0.000001 else Vector3.RIGHT
	var reference := Vector3.UP if absf(x.y) < 0.98 else Vector3.FORWARD
	var z := x.cross(reference).normalized()
	global_transform = Transform3D(Basis(x, z.cross(x), z), at)
	_elapsed = 0.0
	_duration = 0.32 + 0.10 * power
	_material.set_shader_parameter(&"power", power)
	_material.set_shader_parameter(&"phase", 0.0)
	visible = true


func advance(delta: float) -> void:
	if not visible or delta <= 0.0:
		return
	_elapsed += delta
	if _elapsed >= _duration:
		clear()
	else:
		_material.set_shader_parameter(&"phase", _elapsed / _duration)


func clear() -> void:
	visible = false
	_elapsed = 0.0
	_duration = 0.0
