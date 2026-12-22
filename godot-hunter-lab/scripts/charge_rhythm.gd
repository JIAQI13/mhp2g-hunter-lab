extends RefCounted

const Tuning = preload("res://scripts/charge_tuning.gd")
const RULES: Tuning = preload("res://assets/charge_tuning.tres")

var enabled := false:
	set(value):
		if enabled != value:
			clear()
			enabled = value
var bonus_ready: bool:
	get: return _reward_left > 0
var show_reward: bool:
	get: return bonus_ready and RULES.reward_ticks - _reward_left < 30
var accelerated := false
var perfect := false
var riposte_left := 0
var armored := false
var shoulder_step := 0
var _spent := false
var _buffered := false
var _reward_left := 0
var _window := 0
var _fraction := 0.0

func clear() -> void:
	_reward_left = 0
	riposte_left = 0
	begin_charge()

func begin_charge() -> void:
	perfect = false
	_window = 0
	_spent = false
	_buffered = false
	armored = false
	shoulder_step = 0
	_fraction = 0.0
	accelerated = bonus_ready
	_reward_left = 0

func end_tick(still_upswing: bool, had_reward: bool) -> void:
	if had_reward:
		_reward_left = maxi(0, _reward_left - 1)
	riposte_left = maxi(0, riposte_left - 1) if still_upswing else 0

func reward() -> void:
	_reward_left = RULES.reward_ticks
	perfect = false

func open_window() -> void:
	_window = RULES.perfect_ticks

func sample_edge(released: bool) -> void:
	if released and _window > 0:
		perfect = true
		_window = 0
	else:
		_window = maxi(0, _window - 1)

func count_step() -> int:
	if not accelerated:
		return 1
	_fraction += 1.0 / RULES.charge_time_ratio
	var step := floori(_fraction + 1e-6)
	_fraction -= step
	return step

func calls_to(counts: int) -> int:
	if armored:
		return RULES.shoulder_ticks - shoulder_step + 1
	if not accelerated:
		return counts
	return ceili((counts - _fraction) * RULES.charge_time_ratio - 1e-6)

func can_tackle() -> bool:
	return not _spent

func start_tackle() -> void:
	_spent = true
	armored = true

func shoulder_delta(released: bool) -> float:
	_buffered = _buffered or released
	var t := float(shoulder_step) / RULES.shoulder_ticks
	shoulder_step += 1
	var next := float(shoulder_step) / RULES.shoulder_ticks
	return RULES.advance_cm * (smoothstep(0.0, 1.0, next) - smoothstep(0.0, 1.0, t))

func finish_tackle() -> bool:
	armored = false
	return _buffered
