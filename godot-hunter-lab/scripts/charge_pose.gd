extends RefCounted

# Time in render seconds, offsets in the hunter's model space (cm).
const LOCK := 0.060
const RISE := 0.040
const SETTLED := RISE + 0.080
const STEP_CM := 1.6

var shoulder := 0.0
var tier_level := 0
var elapsed := 0.0
var _from_drop := 0.0
var _locked: Array[Transform3D] = []
var _breath_phase := 0.0
var _breath_cm := 0.0
var _upswing: Resource

# Independent of the tier clock: the hold starts at zero and spans tier locks.
func breathe(delta: float, rules: Resource) -> void:
	_upswing = rules
	_breath_phase = fmod(_breath_phase + TAU * rules.breath_hz * delta, TAU)
	_breath_cm = rules.breath_cm * sin(_breath_phase)

func stop_breath() -> void:
	_upswing = null
	_breath_phase = 0.0
	_breath_cm = 0.0

func tier(level: int, world: Array[Transform3D]) -> void:
	_from_drop = _drop_cm()
	tier_level = clampi(level, 1, 3)
	elapsed = 0.0
	_locked.assign(world)

func release() -> void:
	tier_level = 0
	elapsed = 0.0
	_from_drop = 0.0
	_locked.clear()

func advance(delta: float, level: int) -> void:
	if level <= 0:
		if tier_level:
			release()
		return
	elapsed += maxf(delta, 0.0)
	if elapsed >= LOCK and not _locked.is_empty():
		_locked.clear()

func _drop_cm() -> float:
	var step: float = _upswing.drop_per_tier if _upswing else STEP_CM
	return lerpf(_from_drop, step * tier_level, smoothstep(RISE, SETTLED, elapsed))

func _shrug_cm() -> float:
	var peak := 1.8 + 0.4 * tier_level
	if elapsed < RISE:
		return peak * smoothstep(0.0, RISE, elapsed)
	# Dip just below the new stance, then settle.
	if elapsed < 0.090:
		return lerpf(peak, -0.8, smoothstep(RISE, 0.090, elapsed))
	return -0.8 * (1.0 - smoothstep(0.090, SETTLED, elapsed))

func display(world: Array[Transform3D]) -> Array[Transform3D]:
	if not tier_level and not shoulder and not _breath_cm:
		return world
	var pose: Array[Transform3D] = world.duplicate() if _locked.is_empty() else _locked.duplicate()
	var shift := Vector3(0.0, -_drop_cm() - 9.0 * shoulder, 3.0 * shoulder)
	if shift != Vector3.ZERO:
		pose[2].origin += shift
		_bend_leg(pose, 3, shift)
		_bend_leg(pose, 6, shift)
	# Pivot about the waist in hunter space, before the actor's yaw.
	var waist := pose[9].origin
	var pitch := Basis(Vector3.RIGHT, deg_to_rad(28.0) * shoulder)
	var torso := Transform3D(pitch, waist - pitch * waist + shift + Vector3.UP * _breath_cm)
	for bone in range(9, 21):
		pose[bone] = torso * pose[bone]
	if tier_level:
		var amplitude: float = _upswing.tremor_cm if _upswing else 0.32
		var hz: float = _upswing.tremor_hz if _upswing else 11.0
		var tremor := 0.5 * amplitude * (tier_level - 1) * sin(TAU * hz * maxf(0.0, elapsed - SETTLED))
		var arms := Vector3(tremor, _shrug_cm() * (_upswing.shrug_scale if _upswing else 1.0), 0.0)
		for bone in range(11, 19):
			pose[bone].origin += arms
	return pose

# Solve the two segments in the authored bend plane. Never transform the foot.
static func _bend_leg(pose: Array[Transform3D], hip: int, shift: Vector3) -> void:
	var thigh := pose[hip + 1].origin - pose[hip].origin
	var shin := pose[hip + 2].origin - pose[hip + 1].origin
	var bend := thigh.slide((thigh + shin).normalized()).normalized()
	pose[hip].origin += shift
	var span := pose[hip + 2].origin - pose[hip].origin
	var axis := span.normalized()
	var along := (span.length_squared() + thigh.length_squared() - shin.length_squared()) / (2.0 * span.length())
	var reach := sqrt(maxf(0.0, thigh.length_squared() - along * along))
	var bent := axis * along + bend.slide(axis).normalized() * reach
	pose[hip].basis = Basis(Quaternion(thigh.normalized(), bent.normalized())) * pose[hip].basis
	pose[hip + 1].origin = pose[hip].origin + bent
	pose[hip + 1].basis = Basis(Quaternion(shin.normalized(), (span - bent).normalized())) * pose[hip + 1].basis
