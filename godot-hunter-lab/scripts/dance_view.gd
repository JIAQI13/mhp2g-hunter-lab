extends Node3D

# 踏星舞者. The sole pivots are the only input anchors, not the ankles.
const ANKLE := Vector3(0, 0.70, 1.37)
const HIP := 0.82
const SHIN := 4.10
const THIGH := 4.40
const Anklets = preload("res://scripts/leg_anklets.gd")
const KNEE := ANKLE + Vector3.UP * SHIN
enum Joint { TOES, FOOT, SHIN, THIGH }

class Limb:
	var rig := Skeleton3D.new()
	var shin := Node3D.new()

var _landing := MeshInstance3D.new()
var _dial := ShaderMaterial.new()
var _dancer: Node3D
var _skin: StandardMaterial3D
var _pelvis: Node3D
var _left: Limb
var _right: Limb

func _init() -> void:
	_landing.name = "Landing"
	_landing.mesh = PlaneMesh.new()
	_landing.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dial.shader = Shader.new()
	_dial.shader.code = DIAL_SHADER
	_landing.material_override = _dial
	_landing.hide()
	add_child(_landing)

func show_pose(pose: Dictionary, use_fallback: bool, flash: bool) -> void:
	_show_landing(pose)
	if not use_fallback:
		if _dancer:
			_dancer.hide()
		return
	if not _dancer:
		_build_dancer()
	_dancer.show()
	_skin.emission_enabled = flash

	# The balls already include the turn. Solve IK in the body's frame so
	# the knee poles and hip offsets turn without moving those anchors.
	_dancer.basis = Basis(Vector3.UP, pose.get("yaw", 0.0))
	var to_body := _dancer.basis.transposed()
	var left := _plant(_left, to_body * pose.left, pose.left_pitch, pose.get("left_yaw", 0.0))
	var right := _plant(_right, to_body * pose.right, pose.right_pitch, pose.get("right_yaw", 0.0))
	var sway: float = 1.0 - 2.0 * pose.weight
	var pelvis := left.lerp(right, 0.5 + 0.27 * sway) + Vector3.FORWARD * 0.32
	# Keep both soles locked even at the widest diagonal step.
	pelvis.y = minf(9.0 - pose.dip, minf(_reach(left, pelvis.x - HIP, pelvis.z),
			_reach(right, pelvis.x + HIP, pelvis.z)))
	_pelvis.position = pelvis
	_articulate(_left, left, pelvis, -1.0)
	_articulate(_right, right, pelvis, 1.0)

func _plant(limb: Limb, ball: Vector3, degrees: float, yaw: float) -> Vector3:
	var toes := Transform3D(Basis(Vector3.UP, yaw), ball)
	var foot := toes.rotated_local(Vector3.RIGHT, -deg_to_rad(degrees))
	limb.rig.set_bone_pose(Joint.TOES, toes)
	limb.rig.set_bone_pose(Joint.FOOT, foot)
	return foot * ANKLE

func _reach(ankle: Vector3, x: float, z: float) -> float:
	var horizontal := Vector2(x - ankle.x, z - ankle.z)
	var reach := SHIN + THIGH - 0.035
	return ankle.y + sqrt(maxf(0.0, reach * reach - horizontal.length_squared()))

func _articulate(limb: Limb, ankle: Vector3, pelvis: Vector3, side: float) -> void:
	var hip := pelvis + Vector3.RIGHT * (side * HIP)
	var axis := ankle.direction_to(hip)
	var span := ankle.distance_to(hip)
	var along := (SHIN * SHIN + span * span - THIGH * THIGH) / (2.0 * span)
	var pole := Vector3(0.26 * side, 0, -1).slide(axis).normalized()
	var knee := ankle + axis * along + pole * sqrt(maxf(0.0, SHIN * SHIN - along * along))
	limb.shin.transform = _link(ankle, knee)
	limb.rig.set_bone_pose(Joint.SHIN, limb.shin.transform)
	limb.rig.set_bone_pose(Joint.THIGH, _link(knee, hip))

func _link(start: Vector3, end: Vector3) -> Transform3D:
	var up := start.direction_to(end)
	var across := up.cross(Vector3.BACK).normalized()
	return Transform3D(Basis(across, up, across.cross(up)), start)

func hurt_volumes() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not _dancer or not _dancer.visible or not is_inside_tree():
		return result
	var scale_m := global_basis.x.length()
	for limb in [_left, _right]:
		var frame: Transform3D = limb.rig.global_transform
		var toe: Transform3D = frame * limb.rig.get_bone_pose(Joint.TOES)
		var foot: Transform3D = frame * limb.rig.get_bone_pose(Joint.FOOT)
		var ankle: Vector3 = limb.shin.global_position
		var knee: Vector3 = frame * limb.rig.get_bone_pose(Joint.THIGH).origin
		var ball := toe * Vector3(0, 0.27, 0)
		var medial := 1.0 if limb == _left else -1.0
		result.append(_capsule(toe * Vector3(0.31 * medial, 0.16, -0.54),
			toe * Vector3(-0.37 * medial, 0.15, -0.29), 0.28 * scale_m))
		result.append(_capsule(ball, foot * Vector3(0, 0.36, 1.54), 0.43 * scale_m))
		result.append(_capsule(foot * Vector3(0, 0.32, 1.49), ankle, 0.39 * scale_m))
		var mid := ankle.lerp(knee, 0.44)
		result.append(_capsule(ankle, mid, 0.39 * scale_m))
		result.append(_capsule(mid, knee, 0.52 * scale_m))
	return result

func _capsule(a: Vector3, b: Vector3, radius: float) -> Dictionary:
	return {"kind": "capsule", "a": a, "b": b, "radius": radius}

func _show_landing(pose: Dictionary) -> void:
	var stage: String = pose.stage
	var phase := clampf(pose.progress, 0.0, 1.0)
	var alpha := 1.0
	if stage == "recovery":
		alpha = 0.45 * (1.0 - smoothstep(0.0, 0.8, phase))
	_landing.visible = stage in ["windup", "active", "recovery"] and alpha > 0 and pose.radius > 0
	if not _landing.visible:
		return
	var shape: String = pose.get("shape", "disk")
	var radius: float = pose.radius
	var center: Vector3 = pose.center
	var half_lane := Vector3.ZERO
	var inner := 0.0
	if shape == "lane":
		var end: Vector3 = pose.get("lane_end", center)
		half_lane = (end - center).slide(Vector3.UP) * 0.5
	elif shape == "ring":
		inner = clampf(pose.get("inner", 0.0), 0.0, radius)
	var span := half_lane.length()
	var x := half_lane / span if span > 0.0 else Vector3.RIGHT
	var plane := Basis(x * (radius + span), Vector3.UP, x.cross(Vector3.UP) * radius)
	_landing.transform = Transform3D(plane, center + half_lane + Vector3.UP * 0.045)
	_dial.set_shader_parameter("half_span", span / radius)
	_dial.set_shader_parameter("hole", inner / radius)
	_dial.set_shader_parameter("strike", stage == "active")
	_dial.set_shader_parameter("opacity", alpha)
	_dial.set_shader_parameter("phase", phase if stage != "recovery" else 1.0)
	_dial.set_shader_parameter("beat", float(pose.beat))
	_dial.set_shader_parameter("spin", -1.0 if pose.foot == "left" else 1.0)

# All distances in the shader are in units of the damage radius.
const DIAL_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform bool strike;
uniform float phase;
uniform float opacity;
uniform float beat;
uniform float spin;
uniform float half_span;
uniform float hole;

float line(float x, float width, float aa) {
	return 1.0 - smoothstep(width, width + aa, abs(x));
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.x *= 1.0 + half_span;
	vec2 nearest = vec2(clamp(p.x, -half_span, half_span), 0.0);
	float r = length(p - nearest);
	float aa = clamp(fwidth(r), 0.001, 0.038);
	float coverage = 1.0 - smoothstep(1.0 - aa, 1.0, r);
	float band = max(1.0 - hole, 0.0001);
	float edge = r;
	if (hole > 0.0) {
		coverage *= smoothstep(hole, hole + aa, r);
		edge = min(1.0, abs(2.0 * (r - hole) / band - 1.0));
	}
	float rim = smoothstep(strike ? 0.90 : 0.953, strike ? 0.93 : 0.97, edge);
	float sweep = strike ? 0.18 + phase * 0.70 : 0.87 - phase * 0.68;
	float wave = line(r - (hole + band * sweep), band * (strike ? 0.034 : 0.009), aa);
	float trim;
	if (half_span > 0.0) {
		// Chevron train runs from the first cap to the second.
		float y = abs(p.y);
		float arrow = abs(fract((p.x + 0.72 * y - phase * 2.0) / 0.85) - 0.5);
		float flight = line(arrow, 0.034, aa) * (1.0 - smoothstep(0.24, 0.32, y));
		flight *= smoothstep(0.28, 0.46, half_span - abs(p.x));
		float diamond = abs(abs(p.x) - half_span) + y;
		float rails = line(r - 0.80, 0.012, aa);
		trim = max(max(flight, line(diamond - 0.19, 0.027, aa)), max(rails, wave * 0.65));
	} else {
		float a = atan(p.y, p.x + 0.00001) + spin * (phase * 0.55 + beat * 0.35);
		float ticks = line(edge - 0.84, 0.042, aa) * smoothstep(0.84, 0.98, cos(24.0 * a));
		float rays = abs(cos(4.0 * a));
		float star = line(r - 0.125 - 0.18 * pow(rays, 9.0), 0.012, aa);
		if (hole > 0.0) {
			// Keep the orbiting jewels and both tick bands outside the safe hole.
			star = line(edge + abs(sin(4.0 * a)) - 0.31, 0.035, aa / band);
			star = max(star, line(edge - 0.66, 0.014, aa / band) * 0.65);
		}
		trim = max(max(ticks, star), wave);
	}
	float fill = strike ? 0.64 - phase * 0.12 : 0.17 + phase * 0.12;
	vec3 base = strike ? vec3(1.0, 0.09, 0.075) : vec3(1.0, 0.47, 0.045);
	vec3 light = strike ? vec3(1.0, 0.94, 0.73) : vec3(1.0, 0.81, 0.31);
	ALBEDO = mix(base, light, max(rim, trim * 0.88));
	ALPHA = opacity * max(fill + edge*edge * 0.10, max(rim, trim * 0.88)) * coverage;
}
"""

func _build_dancer() -> void:
	_dancer = Node3D.new()
	_dancer.name = "Dancer"
	add_child(_dancer)
	_skin = StandardMaterial3D.new()
	_skin.vertex_color_use_as_albedo = true
	_skin.vertex_color_is_srgb = true
	_skin.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	_skin.disable_receive_shadows = true
	_skin.metallic_specular = 0.18
	_skin.roughness = 1.0
	_skin.emission = Color("ff995d")
	_skin.emission_energy_multiplier = 0.85
	_pelvis = Node3D.new()
	_pelvis.name = "Pelvis"
	_dancer.add_child(_pelvis)
	_left = _build_leg("Left", 1.0)
	_right = _build_leg("Right", -1.0)

func _build_leg(label: String, medial: float) -> Limb:
	var limb := Limb.new()
	var rig := limb.rig
	rig.name = label
	# Independent absolute frames from IK, no animation or physics tick.
	for joint in ["toes", "foot", "shin", "thigh"]:
		rig.add_bone(joint)
	rig.set_bone_rest(Joint.SHIN, Transform3D(Basis.IDENTITY, ANKLE))
	rig.set_bone_rest(Joint.THIGH, Transform3D(Basis.IDENTITY, KNEE))
	var leg := MeshInstance3D.new()
	leg.name = "Leg"
	leg.mesh = _leg_mesh(medial)
	leg.skin = rig.create_skin_from_rest_transforms()
	leg.skeleton = NodePath("..")
	leg.material_override = _skin
	rig.add_child(leg)
	limb.shin.name = "Shin"
	rig.add_child(limb.shin)
	_anklet(limb.shin, medial)
	_dancer.add_child(rig)
	return limb

func _anklet(socket: Node3D, medial: float) -> void:
	# The fitted rig's static builders work at 1:11 scale. The shin here
	# has a known elliptical section, so no skin intersection is needed.
	var path := PackedVector3Array()
	for i in Anklets.SAMPLES:
		var a := TAU * i / Anklets.SAMPLES
		var z := -0.38 * sin(a)
		path.append(Vector3(-medial * 0.34 * cos(a), 0.57 + z * 0.24, z) / 11.0)
	path.append(path[0] + Vector3(-medial * 0.012, -0.042, 0.003))
	Anklets.build(socket, path)
	for part in socket.get_children():
		part.scale = Vector3.ONE * 11.0

func _leg_mesh(medial: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Half width, front/top YZ, back/sole YZ. The section turns from
	# vertical at the ball to horizontal above the heel.
	var rings := [
		[0, 0.14,-0.31, 0.14,-0.31],
		[0.43, 0.25,-0.23, 0.05,-0.23],
		[0.52, 0.34,-0.12, 0.01,-0.12],
		[0.55, 0.39, 0.02, 0.00, 0.02],
		[0.52, 0.43, 0.20, 0.01, 0.20],
		[0.46, 0.49, 0.38, 0.04, 0.44],
		[0.41, 0.54, 0.54, 0.08, 0.68],
		[0.37, 0.61, 0.69, 0.10, 0.93],
		[0.35, 0.67, 0.81, 0.05, 1.16],
		[0.34, 0.72, 0.90, 0.00, 1.39],
		[0.34, 0.77, 0.98, 0.00, 1.57],
		[0.34, 0.81, 1.02, 0.06, 1.75],
		[0.33, 0.88, 1.04, 0.19, 1.84],
		[0.32, 0.94, 1.04, 0.38, 1.85],
		[0.30, 1.01, 1.04, 0.62, 1.79],
		[0.29, 1.08, 1.04, 0.90, 1.73],
	]
	# Horizontal sections: height, half-width, half-depth, depth offset.
	for row in [
		[1.14, 0.286, 0.32, 0.0], [1.42, 0.30, 0.335, 0.0],
		[1.8, 0.34, 0.37, 0.01], [2.25, 0.39, 0.42, 0.035],
		[2.80, 0.47, 0.51, 0.08], [3.18, 0.51, 0.56, 0.09],
		[3.55, 0.52, 0.54, 0.08], [3.93, 0.47, 0.46, 0.05],
		[4.34, 0.42, 0.41, 0.01], [4.57, 0.43, 0.45, -0.025],
		[4.8, 0.46, 0.49, -0.035], [5.03, 0.47, 0.49, -0.02],
		[5.36, 0.50, 0.51, 0.0], [5.96, 0.57, 0.60, 0.025],
		[6.63, 0.65, 0.69, 0.04], [7.35, 0.71, 0.74, 0.03],
		[8.04, 0.74, 0.77, 0.02], [8.85, 0.76, 0.77, 0.0],
		[9.08, 0.75, 0.76, 0.0], [9.15, 0.72, 0.73, 0.0],
		[9.16, 0.0, 0.0, 0.0],
	]:
		var z: float = ANKLE.z + row[3]
		rings.append([row[1], row[0], z - row[2], row[0], z + row[2]])
	var cursor := _loft(st, 0, rings, 28, medial)
	# Medial offset, radius, length. All five pads stay level as the heel rises.
	for digit in [[0.386, 0.138, 0.78], [0.123, 0.103, 0.735], [-0.095, 0.09, 0.675],
			[-0.286, 0.079, 0.59], [-0.449, 0.064, 0.48]]:
		var r: float = digit[1]
		var length: float = digit[2]
		var toe := []
		for row in [[0, 0, 1.08], [0.04, 0.68, 1.04], [0.12, 0.94, 1.02],
				[0.23, 1.0, 1.0], [0.38, 0.94, 1.01], [0.53, 0.87, 1.24],
				[0.70, 1.0, 1.38], [0.90, 1.12, 1.46], [1.12, 0, 1.5]]:
			var z: float = length * (row[0] - 1.0)
			var h: float = r * 1.10 + 0.016
			toe.append([r * row[1], h * (row[2] + row[1]), z, h * (row[2] - row[1]), z])
		cursor = _loft(st, cursor, toe, 16, medial, digit[0] * medial)
	st.generate_normals()
	return st.commit()

func _loft(st: SurfaceTool, cursor: int, rings: Array, sides: int, medial: float, offset := 0.0) -> int:
	var digit := offset != 0.0
	for j in rings.size():
		var row: Array = rings[j]
		var start := cursor + j * sides
		for i in sides:
			var a := TAU * i / sides
			var t := 0.5 + 0.5 * cos(a)
			var p := Vector3(offset + row[0] * sin(a), lerpf(row[3], row[1], t), lerpf(row[4], row[2], t))
			if not digit and p.y < 1.05:
				var arch := maxf(0, 1.0 - absf(p.z - 0.79) / 0.58)
				p.y += 0.14 * arch * sin(a) * medial * (1.0 - t)
				var bone := 0.69 + 0.075 * signf(p.x) * medial
				var bump := Vector2((p.y - bone) / 0.21, (p.z - 1.37) / 0.22)
				p.x += signf(p.x) * 0.068 * exp(-bump.length_squared())
			var color := Color("d59f8c").lerp(Color("ae6c63"), 0.85 * (1.0 - smoothstep(0.0, 1.1, p.y)))
			if digit and j >= 1 and j <= 4 and t > 0.83:
				color = Color("b78479")
			st.set_color(color)
			var bone := Joint.TOES
			var mix := smoothstep(-0.10, 0.25, p.z)
			if p.y > 3.5:
				bone = Joint.SHIN
				mix = smoothstep(KNEE.y - 0.67, KNEE.y + 0.67, p.y)
			elif p.z > 0.45:
				bone = Joint.FOOT
				mix = smoothstep(0.40, 1.11, p.y) * smoothstep(0.50, 1.00, p.z)
			st.set_bones(PackedInt32Array([bone, bone + 1, 0, 0]))
			st.set_weights(PackedFloat32Array([1.0 - mix, mix, 0, 0]))
			st.add_vertex(p)
			if j > 0:
				var u := start + i
				var v := start + (i + 1) % sides
				if j > 1:
					st.add_index(u - sides)
					st.add_index(v - sides)
					st.add_index(u)
				if j < rings.size() - 1:
					st.add_index(u)
					st.add_index(v - sides)
					st.add_index(v)
	return cursor + rings.size() * sides
