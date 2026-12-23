extends RefCounted

# One clock, advanced only by the controller. The authored normal step is 2.
const Rules = preload("res://scripts/upswing_tuning.gd")
const HZ := 30.0
const ACTIVE := 80.0
var rules: Rules = preload("res://assets/upswing_tuning.tres")
var pending := false
var holding := false
var released := false
var level := 0
var ticks := 0
var _thresholds := Vector3i.ZERO
var _timeout := 0
var _hold := 0.0
var _peak := 0.0
var _stride := 0.0

func clear() -> void:
	pending = false
	holding = false
	released = false
	level = 0
	ticks = 0

func begin() -> void:
	pending = true
	# All five routes reach an even sample in [66,78] before record 1 opens.
	_hold = 2.0 * clampi(roundi(rules.hold_frame_time * HZ),33,39)
	_peak = 2.0 * clampi(roundi(rules.peak_frame_time * HZ),42,51)
	_stride = clampf(rules.swing_speed,1.0,1.6) * 2.0
	var last := 0
	for i in 3:
		last = maxi(last + 1, roundi(clampf(rules.tier_seconds[i],0,30) * HZ))
		_thresholds[i] = last
	_timeout = last + maxi(0,roundi(rules.full_grace * HZ))

func steps_to_tier() -> int:
	return _thresholds[level] - ticks if level < 3 else 0

func fraction() -> float:
	if level >= 3:
		return 1.0
	var start := _thresholds[level - 1] if level else 0
	return inverse_lerp(start, _thresholds[level], ticks)

func progress() -> int:
	# Match the three segments of the existing charge meter, including its gaps.
	if level == 3:
		return 80
	return floori(lerpf(level * 30, mini(80, (level + 1) * 30), fraction()))

func _multiplier(values: Vector3, continuous: bool) -> float:
	var base := 1.0
	for i in 3:
		var next := clampf(values[i],base,6.0)
		if level == i:
			return lerpf(base,next,fraction()) if continuous else base
		base = next
	return base

# Return the only spawn for this move. An early release uses the original
# delay equation with the unconsumed blend and animation time.
func advance(pressed: bool, track: Dictionary) -> Dictionary:
	if not pending:
		return {}
	if pressed and ticks < _timeout:
		if track.currentframe >= _hold and track.blend_remaining == 0:
			holding = true
			ticks += 1
			if level < 3 and ticks >= _thresholds[level]:
				level += 1
		return {}
	pending = false
	if not holding:
		return {"start":int(track.currentframe),"blend_count":maxi(0,track.blend_remaining - 1)}
	holding = false
	released = true
	return {"upswing_power":_multiplier(rules.damage,rules.continuous_power),
		"upswing_stagger":_multiplier(rules.stagger,false), "upswing_tier":level,
		"upswing_delay":_steps(ACTIVE - track.currentframe) - 1}

func _steps(distance: float) -> int:
	return maxi(1,ceili(distance / _stride - 0.00001))

func rate(frame: float) -> float:
	if holding:
		return 0.0
	if not released or frame >= _peak:
		return 1.0
	# Never skip the first collision pose or the top, even with a fractional speed.
	var distance := (ACTIVE if frame < ACTIVE else _peak) - frame
	# Reserve one normal stride per remaining tick instead of a tiny final step.
	var left := _steps(distance) - 1
	return 0.5 * (minf(_stride, distance - left * 2.0) if left else distance)
