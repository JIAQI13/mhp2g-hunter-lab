extends RefCounted

const TOES := ["bigtoe", "indextoe", "middletoe", "ringtoe", "littletoe"]
const TOE_RADII := [0.013, 0.010, 0.009, 0.0085, 0.0075]

class Leg:
	var thigh: int
	var calf: int
	var foot: int
	var heel: Vector3
	var axis: float
	var bases: Array[int] = []
	var tips: Array[int] = []
	var offsets: Array[Vector3] = []
	var reaches: Array[float] = []

var _skeleton: Skeleton3D
var _legs: Array[Leg] = []

func bind(skeleton: Skeleton3D) -> bool:
	_skeleton = null
	_legs.clear()
	if not is_instance_valid(skeleton):
		return false
	for suffix in ["_l", "_r"]:
		var leg := Leg.new()
		leg.thigh = skeleton.find_bone("thigh" + suffix)
		leg.calf = skeleton.find_bone("calf" + suffix)
		leg.foot = skeleton.find_bone("foot" + suffix)
		var ball := skeleton.find_bone("ball" + suffix)
		if leg.thigh < 0:
			return false
		var parent := leg.thigh
		for bone in [leg.calf, leg.foot, ball]:
			if bone < 0 or skeleton.get_bone_parent(bone) != parent or skeleton.get_bone_rest(bone).origin.is_zero_approx():
				return false
			parent = bone
		# Local X points along the bone, with opposite signs on the two sides.
		leg.axis = signf(skeleton.get_bone_rest(leg.foot).origin.x)
		# No heel joint: keep most of the ball's drop and reverse some of its reach.
		var forefoot := skeleton.get_bone_rest(ball).origin
		leg.heel = Vector3(forefoot.x * 0.75, -forefoot.y * 0.2, 0)
		for toe in TOES:
			var base := skeleton.find_bone(toe + "_01" + suffix)
			var tip := skeleton.find_bone(toe + "_02" + suffix)
			if base < 0 or tip < 0 or skeleton.get_bone_parent(base) != ball \
					or skeleton.get_bone_parent(tip) != base:
				return false
			var proximal := skeleton.get_bone_rest(tip).origin
			if is_zero_approx(proximal.x):
				return false
			leg.bases.append(base)
			leg.tips.append(tip)
			# Estimate the missing end joint along the moving distal X axis.
			leg.reaches.append(signf(proximal.x) * proximal.length() * 0.85)
			# Lower Y to 65% only in the study rest pose, never in world space.
			var rest := skeleton.get_bone_global_rest(base)
			leg.offsets.append(rest.basis.inverse() * (Vector3.DOWN * rest.origin.y * 0.35))
		_legs.append(leg)
	_skeleton = skeleton
	return true

func volumes() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not is_instance_valid(_skeleton) or not _skeleton.is_inside_tree():
		return result
	# AttackEvents picks the first contact. Keep both sets of ten before legs.
	var limbs: Array[Dictionary] = []
	for leg in _legs:
		var foot := _skeleton.get_bone_global_pose(leg.foot)
		var calf := _skeleton.get_bone_global_pose(leg.calf)
		var thigh := _skeleton.get_bone_global_pose(leg.thigh)
		var shin := foot.origin.lerp(calf.origin, 0.25)
		_append_foot(result, leg, foot, shin)
		_append_leg(limbs, leg.axis, foot.origin, shin, calf, thigh)
	result.append_array(limbs)

	# Global bone poses are skeleton-relative. Placement and uniform scale
	# belong to the caller, and may have changed since bind().
	var world := _skeleton.global_transform
	var scale := world.basis.x.length()
	for zone in result:
		zone.a = world * zone.a
		zone.b = world * zone.b
		zone.radius *= scale
	return result

func _append_foot(result: Array[Dictionary], leg: Leg, foot: Transform3D, shin: Vector3) -> void:
	var bases: Array[Vector3] = []
	var ball := Vector3.ZERO
	for i in TOES.size():
		var base := _skeleton.get_bone_global_pose(leg.bases[i])
		var tip := _skeleton.get_bone_global_pose(leg.tips[i])
		bases.append(base.origin)
		ball += base.origin
		var end := tip.origin + tip.basis.x * leg.reaches[i]
		result.append(_capsule(base * leg.offsets[i], end, TOE_RADII[i]))
	ball /= TOES.size()
	var ankle := foot.origin
	var mid := ball.lerp(ankle, 0.44)
	result.append(_capsule(bases.front(), bases.back(), 0.021))
	result.append(_capsule(ball, mid, 0.026))
	result.append(_capsule(mid, ankle, 0.033))
	result.append(_capsule(foot * leg.heel, ankle, 0.030))
	result.append(_capsule(ankle, shin, 0.034))

# Fractions of the current limb lengths, not asset-space endpoints. Bias the
# calf behind the shin and the quadriceps in front, tapering into the joints.
static func _append_leg(result: Array[Dictionary], axis: float, ankle: Vector3, shin: Vector3,
		calf: Transform3D, thigh: Transform3D) -> void:
	var knee := calf.origin
	var hip := thigh.origin
	var lower := ankle.distance_to(knee)
	var upper := knee.distance_to(hip)
	var back := -calf.basis.y * axis * lower * 0.05
	var low := ankle.lerp(knee, 0.40) + back * 0.5
	var high := ankle.lerp(knee, 0.60) + back
	var top := ankle.lerp(knee, 0.85) + back * 0.75
	result.append(_capsule(shin, low, lower * 0.11))
	result.append(_capsule(low, high, lower * 0.13))
	result.append(_capsule(high, top, lower * 0.15))
	result.append(_capsule(top, knee, lower * 0.15))

	var front := thigh.basis.y * axis * upper * 0.03
	var above_knee := knee.lerp(hip, 0.25) + front
	var middle := knee.lerp(hip, 0.50) + front
	var near_hip := knee.lerp(hip, 0.75) + front * 0.5
	result.append(_capsule(knee, above_knee, upper * 0.16))
	result.append(_capsule(above_knee, middle, upper * 0.19))
	result.append(_capsule(middle, near_hip, upper * 0.22))
	result.append(_capsule(near_hip, knee.lerp(hip, 0.90), upper * 0.23))

static func _capsule(a: Vector3, b: Vector3, radius: float) -> Dictionary:
	return {"kind":"capsule", "a":a, "b":b, "radius":radius}
