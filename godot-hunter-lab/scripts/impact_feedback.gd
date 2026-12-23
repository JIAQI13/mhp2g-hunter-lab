extends Node3D

const Audio = preload("res://scripts/impact_audio.gd")
const Burst = preload("res://scripts/impact_burst.gd")
const UpswingRules = preload("res://scripts/upswing_tuning.gd")
const SWORD_RECORDS := [1, 2, 3, 91, 92, 93]
const BASE_FOV := 48.0
const KICK_TIME := 0.36

var audio := Audio.new()
var burst := Burst.new()
var swings := 0
var hits := 0
var strength := 0.0
var rate := 1.0
var remaining := INF
var charge := 0.0
var flash := 0.0
var tremor := 0.0
var recoil := Vector3.ZERO
var camera_motion := true

var _last_swing := -1
var _cutting_in := false
var _age := KICK_TIME
var _duration := 0.0
var _direction := Vector3.ZERO
var _compression := 0.0
var _detent := 0.0
var _pad := -1
var _rumble_interval := 0.0
var _release_age := KICK_TIME
var _release_fov := 0.0
var _release_lift := 0.0
var _hit_scale := 1.0
var _pull := 4.0

func _ready() -> void:
	add_child(audio)
	add_child(burst)

func clear() -> void:
	audio.clear()
	burst.clear()
	_stop_pad()
	swings = 0
	hits = 0
	_last_swing = -1
	_cutting_in = false
	rate = 1.0
	remaining = INF
	strength = 0.0
	charge = 0.0
	flash = 0.0
	tremor = 0.0
	recoil = Vector3.ZERO
	_age = KICK_TIME
	_compression = 0.0
	_detent = 0.0
	_rumble_interval = 0.0
	_release_age = KICK_TIME
	_hit_scale = 1.0
	_pull = 4.0

func _exit_tree() -> void:
	_stop_pad()

func _stop_pad() -> void:
	if _pad >= 0:
		Input.stop_joy_vibration(_pad)
		_pad = -1

func _rumble(weak: float, strong: float, seconds: float, gain := 1.0) -> void:
	if gain <= 0.0 or DisplayServer.get_name() == "headless":
		return
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		_pad = pads[0]
		Input.start_joy_vibration(_pad, weak * gain, strong * gain, seconds)

func full_charge() -> void:
	charge_tier(3)

func charge_tier(level: int, gain := 1.0) -> void:
	flash = 0.25 + 0.25 * level
	_detent = flash
	_rumble(0.13 + 0.10 * level, 0.18 * level, 0.08, gain)
	_rumble_interval = 0.10

func release_upswing(level: int, rules: UpswingRules) -> void:
	_compression = 0.0
	_detent = 0.0
	_release_age = 0.0
	var power := 0.4 + 0.2 * level
	_release_fov = rules.fov_kick * power
	_release_lift = rules.release_kick * power
	_rumble(0.22 * power, 0.47 * power, 0.065, rules.rumble_scale)

func clash(at: Vector3) -> void:
	_hit_scale = 1.0
	_release_age = KICK_TIME
	_direction = Vector3.UP
	strength = 1.0
	_age = 0.0
	_duration = 0.25
	_resist()
	audio.clash()
	burst.strike(at, _direction, strength)
	_rumble(0.38, 1.0, 0.23)

static func weight(damage: int) -> float:
	# Use nominal power: a finishing hit against 1 HP should still feel heavy.
	return clampf(float(damage) / 143.0, 0.0, 1.0)

func swing(id: int, damage: int, accelerated := false) -> void:
	if id <= _last_swing:
		return
	_last_swing = id
	swings += 1
	var power := weight(damage)
	audio.swing(power)
	if rate == 1.0 and not accelerated:
		rate = 1.12 + 0.14 * power
		remaining = 0.085

func strike(event: Dictionary, travel: Vector3, blade_y := 0.0, rules: UpswingRules = null) -> void:
	if event.record not in SWORD_RECORDS or event.applied_damage <= 0:
		return
	hits += 1
	strength = weight(event.damage)
	_direction = travel.normalized()
	if event.record == 2:
		_direction.y *= 0.25
		if _direction.length_squared() < 0.01:
			_direction = Vector3.RIGHT
	else:
		_direction.y = 1.0 if event.record == 1 else -1.0
	_direction = _direction.normalized()
	_age = 0.0
	_duration = 0.04 + 0.15 * strength
	_hit_scale = 1.0
	var gain := 1.0
	if rules != null and event.has("upswing_tier"):
		_duration += rules.extra_hit_slow * event.upswing_tier / 3.0
		_hit_scale = rules.hit_kick_scale
		gain = rules.rumble_scale
	# A close target can touch the base of a raised blade. Let the next
	# downstroke pose land before applying resistance, not a fixed wall delay.
	_cutting_in = event.record in [3, 91, 92, 93] and blade_y > 0.85
	if _cutting_in:
		rate = 1.32
		remaining = INF
	else:
		_resist()
	audio.hit(strength)
	burst.strike(event.get("impact_position", event.position), _direction, strength)
	_rumble(0.16 + 0.15 * strength, 0.36 + 0.64 * strength, _duration + 0.035, gain)

func on_pose_sampled() -> void:
	if _cutting_in:
		_resist()

func _resist() -> void:
	_cutting_in = false
	rate = 0.08 - 0.045 * strength
	remaining = _duration

# Caller splits real time at both the next simulation tick and the next rate edge.
func advance_clock(seconds: float) -> void:
	remaining -= seconds
	if remaining > 0.0000001:
		return
	if rate < 1.0:
		rate = 1.18 + 0.16 * strength
		remaining = 0.065
	else:
		rate = 1.0
		remaining = INF

# Only presentation uses render time. No timers, actor writes or accumulated offsets.
func advance(delta: float, progress: float, level := 0, rules: UpswingRules = null) -> void:
	burst.advance(delta)
	_age = minf(KICK_TIME, _age + delta)
	_release_age = minf(KICK_TIME, _release_age + delta)
	_pull = rules.fov_pull if rules != null else 4.0
	charge = progress
	flash = maxf(0.0, flash - delta / 0.22)
	_detent = maxf(0.0, _detent - delta / 0.13)
	var tension := 0.3 * charge + 0.7 * level / 3.0
	_compression = move_toward(_compression, tension, delta * (3.2 if charge > 0.0 else 4.0))
	_rumble_interval -= delta
	if charge > 0.0 and _rumble_interval <= 0.0:
		_rumble(0.04 + 0.14 * charge, 0.0, 0.09, rules.rumble_scale if rules != null else 1.0)
		_rumble_interval = 0.08
	tremor = 0.0
	recoil = Vector3.ZERO
	if _age < _duration:
		tremor = cos(TAU * 21.0 * _age) * (1.0 - _age / _duration) * (0.5 + 0.5 * strength)
	if _age < KICK_TIME:
		var push := 0.058 * exp(-15.0 * _age) * cos(23.0 * _age)
		recoil = _direction * (strength * push - 0.012 * tremor)

func apply_camera(camera: Camera3D, focus: Vector3) -> void:
	camera.v_offset = 0.0
	camera.fov = BASE_FOV
	if not camera_motion:
		return
	camera.fov -= _pull * _compression + 1.1 * _detent
	camera.v_offset = -0.032 * _detent
	if _release_age < KICK_TIME:
		var lift := pow(1.0 - _release_age / KICK_TIME, 4)
		camera.fov += _release_fov * lift
		camera.v_offset += _release_lift * lift * cos(35.0 * _release_age)
	if _age >= KICK_TIME:
		return
	var envelope := pow(1.0 - _age / KICK_TIME, 3.0)
	var power := (0.36 + 0.64 * strength) * envelope * _hit_scale
	var local := camera.basis.inverse() * _direction
	var axis := Vector2(local.x, local.y)
	if axis.length() < 0.26:
		axis.x = 0.26 if local.z >= 0 else -0.26
	axis = axis.normalized()
	var shake := Vector2(sin(_age * 114.0), sin(_age * 151.0)) * 0.024
	var offset := (axis * 0.15 * cos(_age * 25.0) + shake) * power
	camera.h_offset += offset.x
	camera.v_offset += offset.y
	camera.fov += 6.0 * power
	camera.position += (burst.global_position - focus).limit_length(1.0) * 0.07 * power
	camera.rotate_object_local(Vector3.BACK, -power * (0.019 * axis.x + 0.009 * axis.y))
