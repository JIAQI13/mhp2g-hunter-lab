extends RefCounted

const Motion := preload("res://scripts/leg_motion.gd")

# Footsie-2 profile, in metres before the training target's uniform scale.
const THIGH := 0.453
const SHIN := 0.424
const WAIST := 1.070

var _center: Vector3
var _rim: Plane
var _palette: Array[Transform3D] = []

# LegMesh has already removed the upper body. Sample both sides in a common
# upright frame: the imported rest pose has one heel and knee raised.
static func fit(rig: Skeleton3D, motion: Motion) -> void:
	var body := rig.get_node("Fitted body") as MeshInstance3D
	motion.sample("FootStand", 0.0)
	var profile := new()
	profile._center = rig.get_bone_global_pose(rig.find_bone("pelvis")).origin * Vector3(1, 0, 1)
	var spine := rig.get_bone_global_pose(rig.find_bone("spine_02"))
	profile._rim = Plane(spine.basis.x.normalized(), spine.origin + spine.basis.x * 0.045)
	for i in body.skin.get_bind_count():
		profile._palette.append(rig.get_bone_global_pose(i) * body.skin.get_bind_pose(i))
	# The new mesh is already standing. Make that pose the bind pose too,
	# without altering the imported Skin or applying the stand transform twice.
	motion.fit_lengths(THIGH, SHIN)
	var hip := rig.get_bone_global_rest(rig.find_bone("pelvis")).origin.y
	var fitted := ArrayMesh.new()
	for s in body.mesh.get_surface_count():
		var arrays := body.mesh.surface_get_arrays(s)
		profile._shape(arrays)
		if s == 0:
			# Preserve the source mask and cover the whole new upper leg.
			var mask: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
			var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			for i in mask.size():
				mask[i].a = maxf(mask[i].a, smoothstep(hip - 0.34, hip - 0.20, points[i].y))
		fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		fitted.surface_set_name(s, body.mesh.surface_get_name(s))
		fitted.surface_set_material(s, body.mesh.surface_get_material(s))

	body.skin = rig.create_skin_from_rest_transforms()
	body.mesh = fitted

func _profile(point: Vector3) -> Vector3:
	var p := point - _center
	var y := p.y
	if y <= 0.085:
		return point
	# Taper about each leg rather than pulling the two ankles together.
	# Fade to the common pelvis axis before the legs meet.
	var axis := Vector3(signf(p.x) * 0.079, 0, 0.032 * smoothstep(0.20, 0.47, y))
	axis *= 1.0 - smoothstep(0.52, 0.76, y)
	# Each factor is relative to the original standing cross section.
	var width := lerpf(1.0, 0.940, smoothstep(0.085, 0.130, y))
	width = lerpf(width, 0.843, smoothstep(0.135, 0.230, y))
	width = lerpf(width, 0.869, smoothstep(0.230, 0.355, y))
	width = lerpf(width, 0.901, smoothstep(0.365, 0.465, y))
	width = lerpf(width, 0.854, smoothstep(0.48, 0.74, y))
	width = lerpf(width, 0.890, smoothstep(0.76, 0.87, y))
	var trunk := smoothstep(0.88, 1.035, y)
	width = lerpf(width, 0.685, trunk)
	var out := axis + (p - axis) * width
	# Keep the sole fixed, lift the knee, then shorten the trunk to a
	# level rim. Share this map across the skin, garment and return edges.
	out.y = y + 0.031 * smoothstep(0.12, 0.47, y) + 0.035 * smoothstep(0.47, 0.76, y)
	out.y = lerpf(out.y, WAIST + _rim.distance_to(point), trunk)
	return out + _center

func _shape(arrays: Array) -> void:
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
	for i in points.size():
		var point := Vector3.ZERO
		var normal := Vector3.ZERO
		var tangent := Vector3(tangents[i*4], tangents[i*4+1], tangents[i*4+2])
		var along := Vector3.ZERO
		for j in range(i*4, i*4+4):
			if weights[j] == 0.0:
				continue
			var pose := _palette[bones[j]]
			point += weights[j] * (pose * points[i])
			normal += weights[j] * (pose.basis * normals[i])
			along += weights[j] * (pose.basis * tangent)
		# Differentiate the same map in the tangent plane. This keeps the
		# original smooth normals at UV seams and the sharp fabric lip.
		var fitted := _profile(point)
		var u := _profile(point + along.normalized() * 0.0005) - fitted
		var v := _profile(point + normal.cross(along).normalized() * 0.0005) - fitted
		points[i] = fitted
		normals[i] = u.cross(v).normalized()
		u = u.normalized()
		for k in 3:
			tangents[i*4+k] = u[k]
