extends RefCounted

# Footsie-2 uses metres, +Z forward, anatomical left at +X. All target
# frames are in skeleton space, independent of the display parent.
const TOES := ["bigtoe", "indextoe", "middletoe", "ringtoe", "littletoe"]
const PELVIS := Basis(Vector3.UP, Vector3.FORWARD, Vector3.LEFT)
const CONTACT_MARGIN := 0.00022
# No heel rock or toe curl in dance: only allow for pad roll and skinning.
const DANCE_MARGIN := 0.00005
const STANDING_REST := &"leg_motion_standing_rest"
const FAN := [-9, -4, 0, 5, 11]
const EXTEND := [37, 35, 32, 28, 24]
const FLEX := [16, 20, 21, 22, 23]
const FOLD := [20, 30, 33, 35, 35]
# Approximate pad lever in proximal phalanx lengths, longest toe first.
const PAD_LEVER := [1.88, 1.73, 1.75, 1.62, 1.45]

class Leg:
	var side: float
	var thigh: int
	var calf: int
	var foot: int
	var ball: int
	var bases: Array[int] = []
	var tips: Array[int] = []
	var hip: Vector3
	var upper: float
	var lower: float
	var flat: Basis
	var forefoot: Basis
	var pivot: Vector3
	var arm: Vector3
	var pole: Vector3
	var ankle: Vector3
	var heading: Basis
	var pitch: Basis
	var pad_rise: float

var _skeleton: Skeleton3D
var _root: int
var _pelvis: int
var _legs: Array[Leg] = []
var _center: Vector3
var _width: float

func bind(skeleton: Skeleton3D) -> bool:
	_skeleton = null
	_legs.clear()
	if not is_instance_valid(skeleton):
		return false
	_root = skeleton.find_bone("root")
	_pelvis = skeleton.find_bone("pelvis")
	if _root < 0 or _pelvis < 0 or skeleton.get_bone_parent(_root) != -1 \
			or skeleton.get_bone_parent(_pelvis) != _root:
		return false
	var standing := skeleton.has_meta(STANDING_REST)
	for suffix in ["_l", "_r"]:
		var leg := Leg.new()
		leg.side = 1.0 if suffix == "_l" else -1.0
		leg.thigh = skeleton.find_bone("thigh" + suffix)
		leg.calf = skeleton.find_bone("calf" + suffix)
		leg.foot = skeleton.find_bone("foot" + suffix)
		leg.ball = skeleton.find_bone("ball" + suffix)
		var parent := _pelvis
		for bone in [leg.thigh, leg.calf, leg.foot, leg.ball]:
			if bone < 0 or skeleton.get_bone_parent(bone) != parent:
				return false
			parent = bone
		for toe in TOES:
			var base := skeleton.find_bone(toe + "_01" + suffix)
			var tip := skeleton.find_bone(toe + "_02" + suffix)
			if base < 0 or tip < 0 or skeleton.get_bone_parent(base) != leg.ball \
					or skeleton.get_bone_parent(tip) != base:
				return false
			leg.bases.append(base)
			leg.tips.append(tip)
		leg.hip = PELVIS * skeleton.get_bone_rest(leg.thigh).origin
		leg.upper = skeleton.get_bone_rest(leg.calf).origin.length()
		leg.lower = skeleton.get_bone_rest(leg.foot).origin.length()
		if minf(leg.upper, leg.lower) <= 0.0:
			return false
		# The export is already standing on the right heel and both toe
		# pads. Square the ball headings without undoing their ground contact.
		var ball := skeleton.get_bone_global_rest(leg.ball)
		leg.pivot = ball.origin
		leg.forefoot = _square(ball.basis)
		# Level the ankle separately. The uncompressed left heel pad is
		# deeper than the loaded right one in the baked skin.
		if standing:
			# The fitted bind pose already includes the sole correction.
			leg.pivot.y -= CONTACT_MARGIN
			leg.forefoot = ball.basis
			leg.flat = skeleton.get_bone_global_rest(leg.foot).basis
		elif leg.side > 0.0:
			leg.flat = Basis(Vector3.RIGHT, deg_to_rad(0.55)) * PELVIS
		else:
			leg.flat = Basis(Vector3.RIGHT, 0.001) * _square(skeleton.get_bone_global_rest(leg.foot).basis)
		leg.arm = leg.flat * skeleton.get_bone_rest(leg.ball).origin
		leg.pole = Vector3(leg.arm.x, 0.0, leg.arm.z).normalized()
		if leg.pole.is_zero_approx():
			return false
		_legs.append(leg)

	# Widen the crossed stance symmetrically around the original ball midpoint.
	_center = (_legs[0].pivot + _legs[1].pivot) * 0.5
	if standing:
		_center.x -= (_legs[0].arm.x + _legs[1].arm.x) * 0.5
	_center.y = 0.0
	_width = 0.75 * (_legs[0].hip.x - _legs[1].hip.x)
	for leg in _legs:
		leg.pivot.x = _center.x + leg.side * _width * 0.5 + leg.arm.x
		leg.pivot.z = _center.z
	_center.z -= (_legs[0].arm.z + _legs[1].arm.z) * 0.5
	_skeleton = skeleton
	return true

func _square(frame: Basis) -> Basis:
	return Basis(Vector3.UP, atan2(-frame.z.z, -frame.z.x)) * frame

# Only for an instance about to be rebound. Keep the original contact
# pivots and foot calibration while changing the two links solved by IK.
func fit_lengths(upper: float, lower: float) -> void:
	for leg in _legs:
		for joint in [leg.thigh, leg.calf]:
			var ratio := upper / leg.upper if joint == leg.thigh else lower / leg.lower
			for child in _skeleton.get_bone_children(joint):
				# The endpoint and twist joints lie along X; the corrective
				# branch is rooted at the pivot and has no length to scale.
				var rest := _skeleton.get_bone_rest(child)
				rest.origin.x *= ratio
				_skeleton.set_bone_rest(child, rest)
				_skeleton.set_bone_pose(child, rest)
		leg.upper = upper
		leg.lower = lower
	sample("FootStand", 0.0)
	for i in _skeleton.get_bone_count():
		_skeleton.set_bone_rest(i, _skeleton.get_bone_pose(i))
	_skeleton.set_meta(STANDING_REST, true)

func sample(clip: String, seconds: float, strength: float = 1.0) -> void:
	if not is_instance_valid(_skeleton):
		return
	# Humanoit footTestKeys, in seconds, degrees and percentage points.
	strength = clampf(strength, 0.0, 1.0)
	var phase := fmod(seconds, 4.0) * PI * 0.5
	var amount := (1.0 - cos(phase)) * 0.5 * strength
	var raise := 26.0 * amount if clip == "FootRaise" else 0.0
	var spread := 85.0 * amount if clip == "FootSpread" else 0.0
	var curl := 54.0 * amount if clip == "FootCurl" else 0.0
	var lift := 1.1 * curl
	var shift := 0.38 * sin(phase) * strength if clip == "FootShift" else 0.0
	var previous := 0.38 * sin(phase - 0.075 * PI * 0.5) * strength if clip == "FootShift" else 0.0
	var pelvis := _center + Vector3(shift * _width, 0.0, 0.003 * raise)
	for leg in _legs:
		var load := 0.5 + leg.side * shift
		var prev := 0.5 + leg.side * previous
		# Approximate pad recovery with a small, load-dependent heel rock.
		var strain := lerpf(log(1.0 + 2.0 * load), log(1.0 + 2.0 * prev),
				exp(-0.075 * (34.0 if load >= prev else 16.0)))
		var rock := 0.005 * (log(2.0) - strain)
		leg.heading = Basis.IDENTITY
		leg.pitch = Basis(Vector3.RIGHT, deg_to_rad(raise) + rock)
		# The right skin blends the ankle into the pad ahead of the ball.
		# Give that pad room as it rolls and tilt the digits back to contact.
		leg.pad_rise = 0.009 * sin(deg_to_rad(raise)) if leg.side < 0.0 else 0.0
		# Contact margin plus the small body rise as the shorter toes fold.
		var clearance := CONTACT_MARGIN + leg.pad_rise + 0.000023 * curl
		leg.ankle = leg.pivot + Vector3.UP * clearance - leg.pitch * leg.arm
	_apply(pelvis, spread, curl, lift)

# Both ball targets and dip are in skeleton metres. The ball joint sits
# above its contact patch even when the sole is on the floor.
func dance(left: Vector3, right: Vector3, left_pitch: float, right_pitch: float,
		weight: float, dip: float, left_yaw := 0.0, right_yaw := 0.0) -> void:
	if not is_instance_valid(_skeleton):
		return
	for leg in _legs:
		var ball := left if leg.side > 0.0 else right
		var angle := deg_to_rad(left_pitch if leg.side > 0.0 else right_pitch)
		leg.heading = Basis(Vector3.UP, left_yaw if leg.side > 0.0 else right_yaw)
		leg.pitch = Basis(Vector3.RIGHT, angle)
		leg.pad_rise = 0.009 * sin(angle) if leg.side < 0.0 else 0.0
		ball.y += leg.pivot.y + DANCE_MARGIN + leg.pad_rise
		leg.ankle = ball - leg.heading * (leg.pitch * leg.arm)
	var pelvis := _legs[1].ankle.lerp(_legs[0].ankle, weight)
	pelvis.y = 0.0
	# Soften and open both knees as the feet cross, without yawing the pads.
	var hip_width := _legs[0].hip.x - _legs[1].hip.x
	var crossing := 1.0 - smoothstep(0.0, hip_width, left.x - right.x)
	_apply(pelvis, 0.0, 0.0, 0.0, dip, crossing)

func _apply(pelvis: Vector3, spread: float, curl: float, lift: float,
		dip := 0.0, crossing := 0.0) -> void:
	var heights: Array[float] = []
	for leg in _legs:
		var span := leg.ankle - pelvis - leg.hip
		var reach := (leg.upper + leg.lower) * lerpf(0.9985, 0.988, crossing)
		heights.append(span.y + sqrt(maxf(0.0, reach * reach - span.x * span.x - span.z * span.z)))
	# Soft minimum from prepareLegs: never fully lock either knee.
	pelvis.y = (heights[0] + heights[1] - Vector2(heights[0] - heights[1], 0.002).length()) * 0.5 - dip
	var root := _skeleton.get_bone_rest(_root)
	root.origin = pelvis - root.basis * _skeleton.get_bone_rest(_pelvis).origin
	_skeleton.set_bone_pose(_root, root)
	_pose(_pelvis, root.basis.transposed() * PELVIS)
	for leg in _legs:
		_solve(leg, pelvis + leg.hip, leg.heading * leg.pole + Vector3.RIGHT * (leg.side * 0.4 * crossing))
		_digits(leg, spread * 0.01, curl * 0.01, lift * 0.01)
	if not _skeleton.is_inside_tree():
		# Godot 4.8 skips pose-cache invalidation on detached skeletons.
		# Reasserting the existing flag dirties the hierarchy for immediate FK.
		_skeleton.set_bone_enabled(_root, _skeleton.is_bone_enabled(_root))

func _pose(bone: int, basis: Basis) -> void:
	_skeleton.set_bone_pose(bone, Transform3D(basis, _skeleton.get_bone_rest(bone).origin))

func _solve(leg: Leg, hip: Vector3, pole: Vector3) -> void:
	var span := leg.ankle - hip
	var distance := span.length()
	var along := (leg.upper * leg.upper + distance * distance - leg.lower * leg.lower) / (2.0 * distance)
	var height := sqrt(maxf(0.0, leg.upper * leg.upper - along * along))
	var normal := span.cross(pole).normalized()
	var upper := span.normalized() * along + normal.cross(span).normalized() * height
	var thigh := _frame(upper, normal, leg.side)
	var calf := _frame(span - upper, normal, leg.side)
	var foot := leg.pitch * leg.flat
	_pose(leg.thigh, PELVIS.transposed() * thigh)
	_pose(leg.calf, thigh.transposed() * calf)
	# Both ankle and forefoot share heading, so it cancels in the local ball pose.
	_pose(leg.foot, calf.transposed() * (leg.heading * foot))
	_pose(leg.ball, foot.transposed() * leg.forefoot)

func _frame(direction: Vector3, normal: Vector3, side: float) -> Basis:
	var x := -side * direction.normalized()
	return Basis(x, normal.cross(x), normal)

func _digits(leg: Leg, fan: float, curl: float, lift: float) -> void:
	# digitAngles with no per-toe overrides. Spread about vertical rather
	# than a pitched local axis, so the toe pads fan along the ground.
	for i in TOES.size():
		var yaw: float = FAN[i] * (fan + 0.33 * curl + 0.45 * lift)
		var mtp: float = EXTEND[i] * lift - FLEX[i] * curl
		var ip: float = FOLD[i] * curl - 4.0 * lift
		var base := leg.bases[i]
		var tip := leg.tips[i]
		var turn := Basis(Vector3.UP, deg_to_rad(leg.side * yaw))
		var length := _skeleton.get_bone_rest(tip).origin.length()
		var lever: float = PAD_LEVER[i] * length
		var bend := Basis(Vector3.RIGHT, atan2(leg.pad_rise, lever) - deg_to_rad(mtp))
		var neutral := leg.forefoot * _skeleton.get_bone_rest(base).basis
		_pose(base, leg.forefoot.transposed() * turn * bend * neutral)
		_pose(tip, _skeleton.get_bone_rest(tip).basis * Basis(Vector3.BACK, deg_to_rad(-ip)))
