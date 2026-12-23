extends Node3D

# Model coordinates match the existing grip: the wrap is at -66..0, blade along +Z.
const SIDES := 40
const NECK := 32.0
const TIP := 229.0
const LENGTH := TIP - NECK
const MAX_BEND := 0.76
const MAX_TREMOR_CM := 2.0

var body := MeshInstance3D.new()
var trail := Trail3D.new()
var bend := Vector2.ZERO
var feedback_charge := 0.0
var feedback_flash := 0.0
var feedback_tremor := 0.0
var tip_offset_cm: float:
	get:
		return feedback_tremor * MAX_TREMOR_CM
var _rubber := ShaderMaterial.new()
var _gold := StandardMaterial3D.new()
var _wrap := StandardMaterial3D.new()
var _grip_glow := ShaderMaterial.new()
var _gel_glow := ShaderMaterial.new()
var _velocity := Vector2.ZERO
var _previous_motion := Vector2.ZERO
var _previous_tip := Vector3.ZERO
var _previous_origin := Vector3.ZERO
var _tracking := false

func _ready() -> void:
	body.name = "BerryGel"
	body.mesh = _build_mesh()
	body.custom_aabb = body.mesh.get_aabb().grow(LENGTH * MAX_BEND * 0.5)
	add_child(body)
	var view := get_parent() as HunterView
	if view != null:
		view.bind_upswing_glow(_set_glow)
	trail.name = "TipLight"
	trail.emitting = false
	trail.min_section_length = 0.035
	trail.lifetime = 0.15
	trail.width = 0.46
	trail.width_curve = Curve.new()
	trail.width_curve.add_point(Vector2(0, 1))
	trail.width_curve.add_point(Vector2(1, 0))
	trail.color_gradient = Gradient.new()
	trail.color_gradient.offsets = PackedFloat32Array([0.0, 0.32, 1.0])
	trail.color_gradient.colors = PackedColorArray([Color("fff7dfff"), Color("ff83c2cc"), Color("ee216b00")])
	# Bind only after the shader is ready, or the trail can retain an empty material.
	var light := ShaderMaterial.new()
	light.shader = Shader.new()
	light.shader.code = TRAIL_SHADER
	trail.material_mode = Trail3D.MATERIAL_MODE_CUSTOM
	trail.material = light
	add_child(trail)

func _build_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	_gold.albedo_color = Color("ffc271")
	_gold.metallic = 0.62
	_gold.roughness = 0.24
	_wrap.albedo_color = Color("352340")
	_wrap.roughness = 0.6
	var grip := [Vector2(-78, 0), Vector2(-77, 3.5)]
	for i in range(15):
		var z := -75.0 + i * 5
		grip.append_array([Vector2(z, 3.4), Vector2(z + 1, 3.9), Vector2(z + 4, 3.9)])
	grip.append_array([Vector2(2, 3.7), Vector2(2, 0)])
	_spin(mesh, grip, _wrap, Vector3(0.4, 0, 0))
	_spin(mesh, [Vector2(-84, 0), Vector2(-83, 4), Vector2(-80, 6), Vector2(-76, 6),
		Vector2(-75, 4), Vector2(-73, 4.3), Vector2(-72, 0)], _gold)
	_spin(mesh, [Vector2(0, 0), Vector2(1, 6), Vector2(4, 8), Vector2(6, 25),
		Vector2(8, 28), Vector2(11, 28), Vector2(12, 25), Vector2(12, 0)], _gold)

	_grip_glow.shader = HunterView.GLOW
	_gel_glow.shader = Shader.new()
	_gel_glow.shader.code = HunterView.GLOW.code + GEL_VERTEX
	_rubber.shader = Shader.new()
	_rubber.shader.code = "shader_type spatial;\n" + GEL_VERTEX + GEL_FRAGMENT
	for material in [_rubber, _gel_glow]:
		material.set_shader_parameter(&"neck", NECK)
		material.set_shader_parameter(&"span", LENGTH)
	var profile := [Vector2(9, 0), Vector2(10, 24), Vector2(12, 30), Vector2(15, 31),
		Vector2(18, 30), Vector2(21, 27), Vector2(25, 23), Vector2(32, 21)]
	for z in range(36, 164, 4):
		var radius := 20.5 + 1.6 * sin((z - 32) * 0.028)
		if z < 84:
			radius += 1.25 * cos((z - 40) * TAU / 16)
		profile.append(Vector2(z, radius))
	profile.append_array([Vector2(164, 19), Vector2(169, 18.2), Vector2(173, 17.5),
		Vector2(175, 18), Vector2(176, 22), Vector2(178, 26), Vector2(181, 27),
		Vector2(185, 27), Vector2(191, 26.5), Vector2(197, 25.5), Vector2(203, 24),
		Vector2(209, 22.5), Vector2(215, 20), Vector2(220, 17), Vector2(224, 13),
		Vector2(227, 9), Vector2(228.5, 5), Vector2(TIP, 0)])
	_spin(mesh, profile, _rubber)
	var lobe := []
	for i in range(21):
		var a := PI * i / 20.0
		lobe.append(Vector2(30 - 19 * cos(a), 16 * sin(a)))
	for side in [-1, 1]:
		_spin(mesh, lobe, _rubber, Vector3(side * 18, -6, 0))
	return mesh

func _set_glow(color: Color, energy: float) -> void:
	var enabled := energy > 0.0
	_rubber.set_shader_parameter(&"upswing_tint", color if enabled else Color.TRANSPARENT)
	if enabled:
		_grip_glow.set_shader_parameter(&"glow_color", color)
		_grip_glow.set_shader_parameter(&"glow_energy", energy)
		_gel_glow.set_shader_parameter(&"glow_color", color)
		_gel_glow.set_shader_parameter(&"glow_energy", energy)
	if enabled == (_rubber.next_pass != null):
		return
	_wrap.next_pass = _grip_glow if enabled else null
	_gold.next_pass = _wrap.next_pass
	_rubber.next_pass = _gel_glow if enabled else null
	if enabled:
		_gel_glow.set_shader_parameter(&"flex", bend)
		_gel_glow.set_shader_parameter(&"tip_offset_cm", tip_offset_cm)

func _set_flex() -> void:
	_rubber.set_shader_parameter(&"flex", bend)
	if _rubber.next_pass:
		_gel_glow.set_shader_parameter(&"flex", bend)

# A profile is an ordered set of (axial position, radius) pairs. Share the
# seam and average the adjacent tangents for smooth highlights around rims.
func _spin(mesh: ArrayMesh, profile: Array, material: Material, offset := Vector3.ZERO) -> void:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in range(profile.size()):
		var ring: Vector2 = profile[i]
		var tangent: Vector2 = (profile[mini(i + 1, profile.size() - 1)] - profile[maxi(i - 1, 0)]).normalized()
		for j in range(SIDES):
			var a := TAU * j / SIDES
			var radial := Vector3(cos(a), sin(a), 0)
			points.append(offset + radial * ring.y + Vector3.BACK * ring.x)
			normals.append(radial * tangent.x - Vector3.BACK * tangent.y)
			if i == 0:
				continue
			var u := (i - 1) * SIDES + j
			var v := (i - 1) * SIDES + (j + 1) % SIDES
			if profile[i - 1].y > 0.001:
				indices.append_array([u, u + SIDES, v])
			if ring.y > 0.001:
				indices.append_array([v, u + SIDES, v + SIDES])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)

func clear() -> void:
	_tracking = false
	bend = Vector2.ZERO
	_velocity = Vector2.ZERO
	_previous_motion = Vector2.ZERO
	_set_flex()
	trail.emitting = false
	trail.clear()
	set_feedback(0.0, 0.0, 0.0)

# View samples can change between simulation ticks, including during hit stop.
func set_feedback(charge: float, flash: float, tremor: float) -> void:
	feedback_charge = clampf(charge, 0.0, 1.0)
	feedback_flash = clampf(flash, 0.0, 1.0)
	feedback_tremor = clampf(tremor, -1.0, 1.0)
	_rubber.set_shader_parameter("charge", feedback_charge)
	_rubber.set_shader_parameter("flash", feedback_flash)
	_rubber.set_shader_parameter("tip_offset_cm", tip_offset_cm)
	if _rubber.next_pass:
		_gel_glow.set_shader_parameter(&"tip_offset_cm", tip_offset_cm)
	trail.position = body.transform * tip_local()

# The shader adds the full local X offset after bending the last ring.
func tip_local() -> Vector3:
	var angle := bend.length()
	if angle < 0.0001:
		return Vector3(tip_offset_cm, 0.0, TIP)
	var lateral := bend * (LENGTH * (1.0 - cos(angle)) / (angle * angle))
	return Vector3(lateral.x + tip_offset_cm, lateral.y, NECK + LENGTH * sin(angle) / angle)

# Integrate in simulation ticks, not in redraws. Project the rigid tip's
# displacement into the two axes perpendicular to the current grip.
func step(mount: Transform3D, held: bool, swinging: bool, frozen := false) -> void:
	body.transform = mount
	var world := body.global_transform
	var tip := world * (Vector3.BACK * TIP)
	if not held or not _tracking or world.origin.distance_to(_previous_origin) > 1.7:
		if _tracking:
			clear()
		_tracking = held
	elif not frozen:
		var local := world.basis.inverse() * (tip - _previous_tip)
		var motion := Vector2(local.x, local.y) / LENGTH
		_velocity = 0.70 * _velocity - 0.32 * bend - 0.40 * (motion - _previous_motion) - 0.14 * motion
		bend = (bend + _velocity).limit_length(MAX_BEND)
		_previous_motion = motion
		_set_flex()
		trail.emitting = swinging and tip.distance_to(_previous_tip) > 0.055
	_previous_origin = world.origin
	_previous_tip = tip
	trail.position = mount * tip_local()

const GEL_VERTEX := """
uniform vec2 flex = vec2(0.0);
uniform float neck;
uniform float span;
uniform float tip_offset_cm = 0.0;
varying float height;

void vertex() {
	height = VERTEX.z;
	float angle = length(flex);
	if (height > neck && angle >= 0.0001) {
		vec2 dir = flex / angle;
		float a = angle * (height - neck) / span;
		float r = span / angle;
		float d = dot(VERTEX.xy, dir);
		// Half-angle form avoids cancellation near rest.
		float half_sine = sin(a * 0.5);
		VERTEX.xy += dir * (r - d) * 2.0 * half_sine * half_sine;
		VERTEX.z = neck + (r - d) * sin(a);
		float n = dot(NORMAL.xy, dir);
		NORMAL.xy += dir * (n * (cos(a) - 1.0) + NORMAL.z * sin(a));
		NORMAL.z = NORMAL.z * cos(a) - n * sin(a);
	}
	VERTEX.x += tip_offset_cm * smoothstep(0.5, 1.0, (height - neck) / span);
}
"""

const GEL_FRAGMENT := """
uniform float charge = 0.0;
uniform float flash = 0.0;
uniform vec4 upswing_tint : source_color = vec4(0.0);

void fragment() {
	float cap = smoothstep(174.0, 182.0, height);
	vec3 gel = mix(vec3(0.62, 0.07, 0.23), vec3(0.86, 0.30, 0.46), smoothstep(20.0, 148.0, height));
	gel = mix(gel, vec3(0.84, 0.13, 0.29), cap);
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), 2.5);
	float along = (height - neck) / span;
	float warmth = charge * (1.0 - 0.65 * smoothstep(charge, charge + 0.25, along));
	float glint = flash * (0.65 + 0.35 * cap);
	vec3 amber = mix(vec3(1.0, 0.32, 0.06), upswing_tint.rgb, upswing_tint.a);
	vec3 gold = mix(vec3(1.0, 0.65, 0.09), upswing_tint.rgb, upswing_tint.a);
	ALBEDO = mix(mix(gel, amber, 0.55 * warmth), gold, glint);
	ROUGHNESS = 0.36 - 0.07 * cap;
	SPECULAR = 0.65;
	vec3 edge = mix(vec3(1.0, 0.46, 0.51), gold, flash);
	EMISSION = gel * 0.09 + edge * rim * 0.44
		+ amber * warmth * (0.35 + 0.45 * rim) + gold * glint * 0.58;
}
"""

const TRAIL_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

void vertex() {
	// Trail3D billboard vertices share a centerline. CUSTOM0 holds tangent and signed width.
	vec3 eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	vec3 side = cross(VERTEX - eye, CUSTOM0.xyz);
	float len2 = dot(side, side);
	if (len2 > 0.0000001) {
		VERTEX += side * (CUSTOM0.w * inversesqrt(len2));
	}
}

void fragment() {
	float d = abs(UV.y * 2.0 - 1.0);
	float core = 1.0 - smoothstep(0.02, 0.24, d);
	float glow = 1.0 - smoothstep(0.0, 1.0, d);
	ALBEDO = COLOR.rgb + vec3(0.40, 0.20, 0.08) * core;
	ALPHA = COLOR.a * (0.48 * glow + 0.52 * core);
}
"""
