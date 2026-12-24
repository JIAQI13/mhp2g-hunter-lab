extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const SCRIPT := "res://scripts/dance_strike.gd"
const ORIGIN := Vector3(3, 0, -2)

var player := HunterController.new()
var strike
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	var script = load(SCRIPT) if ResourceLoader.exists(SCRIPT) else null
	_check(script != null and script.can_instantiate(), "load dance_strike.gd")
	if failures.is_empty():
		strike = script.new()
		_check(strike is RefCounted and script.get_global_name() == &"", "local RefCounted")
		_check(strike.has_method("resolve") and strike.has_method("reset"), "strike API")
		var animator := HunterAnimator.new()
		_check(animator.load_data(), "load hunter animation data")
		player.configure(animator)
		_check(player.state.ready, "real hunter ready")
	if failures.is_empty():
		_contact()
		_shapes()
		_invalid_shapes()
		for shape in ["disk", "lane", "ring"]:
			_guard(shape)
			_evade(shape)
		_rejected()
	var written := Results.write("dance_strike_results.json", {
		"engine": Engine.get_version_info().string, "checks": checks, "failures": failures,
	})
	quit(0 if written and failures.is_empty() else 1)

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		print("ASSERT FAIL: ", label)

func _pose(id := 0) -> Dictionary:
	return {"stage": "active", "center": Vector3.ZERO, "radius": 1.25,
		"damage": 20, "impact": 10, "step_id": id}

func _tick(held := 0) -> Dictionary:
	return player.tick(held, 0, 0)

func _contact() -> void:
	var origin := ORIGIN
	var pose := _pose()
	pose.center = Vector3(-1, 0, 3)
	var landing := Vector3(2, 0, 1)
	player.state.position = landing * 100.0
	for stage in ["windup", "recovery", "end", "unknown"]:
		pose.stage = stage
		_check(strike.resolve(pose, origin, player) == {}, "ignore " + stage)
	pose.stage = "active"
	player.state.position += Vector3(-76, 0, 100)
	_check(strike.resolve(pose, origin, player) == {}, "outside circle, no hunter radius")
	_check(_tick().hp == 100, "no hidden queue on miss")
	player.state.position = landing * 100.0 + Vector3(-75, 0, 100)
	var original := pose.duplicate()
	var hit: Dictionary = strike.resolve(pose, origin, player)
	_check(hit == {"event": "incoming_contact", "status": "pending", "position": landing,
		"damage": 20, "impact": 10, "step_id": 0}, "inclusive rim, translated world meters")
	_check(pose == original and player.state.hp == 100, "no pose edit or direct damage")
	_check(strike.resolve(pose, origin, player) == {}, "same tick once")
	var hurt := _tick()
	_check(hurt.hp == 80 and hurt.recovery == "light" and hurt.yaw == 58824,
		"next tick consumes light hit with wrapped landing-to-player yaw")
	player.state.position = landing * 100.0
	_check(player.attack_collision_allowed() and strike.resolve(pose, origin, player) == {},
		"same step blocked after queue drains")
	pose.step_id = 2
	_check(strike.resolve(pose, origin, player).get("status") == "pending", "new step")
	_check(_tick().hp == 60, "second hit once")
	player.state.position = landing * 100.0
	pose.step_id = 0
	_check(strike.resolve(pose, origin, player) == {}, "stale step cannot replay")
	strike.reset()
	_check(strike.resolve(pose, origin, player).get("status") == "pending", "reset admits step zero")

# Each row starts with an empty queue. A null source means no contact, even next tick.
func _shape_case(pose: Dictionary, feet: Vector3, expected, label: String) -> void:
	player.reset()
	strike.reset()
	player.state.position = feet
	var hit: Dictionary = strike.resolve(pose, ORIGIN, player)
	if expected == null:
		_check(hit == {} and _tick().hp == 100, label)
	else:
		_check(hit.get("position") == expected and hit.get("status") == "pending"
			and _tick().hp == 80, label)

func _shapes() -> void:
	var pose := _pose(9)
	pose.center = Vector3(-1, 0, 3)
	var center := Vector3(2, 0, 1)
	pose.shape = "disk"
	_shape_case(pose, Vector3(200, 0, 100), center, "explicit disk center")
	_shape_case(pose, Vector3(326, 0, 100), null, "explicit disk outside")

	# World segment (2,1) -> (5,5); perpendicular unit vector (-0.8,0.6).
	pose.shape = "lane"
	pose.lane_end = Vector3(2, 0, 7)
	pose.radius = 1.0
	_shape_case(pose, Vector3(350, 0, 300), Vector3(3.5, 0, 3), "lane axis")
	_shape_case(pose, Vector3(270, 0, 360), Vector3(3.5, 0, 3), "lane side inclusive")
	_shape_case(pose, Vector3(269, 0, 360), null, "lane outside side")
	_shape_case(pose, Vector3(140, 0, 20), center, "lane start cap inclusive")
	_shape_case(pose, Vector3(139, 0, 20), null, "lane before start cap")
	_shape_case(pose, Vector3(560, 0, 580), Vector3(5, 0, 5), "lane end cap inclusive")
	_shape_case(pose, Vector3(561, 0, 580), null, "lane beyond end cap")

	pose.shape = "ring"
	pose.inner = 0.75
	pose.radius = 1.25
	_shape_case(pose, Vector3(200, 0, 100), null, "ring center safe")
	_shape_case(pose, Vector3(244, 0, 160), null, "ring inside hole")
	_shape_case(pose, Vector3(245, 0, 160), center, "ring inner inclusive")
	_shape_case(pose, Vector3(260, 0, 180), center, "ring band")
	_shape_case(pose, Vector3(275, 0, 200), center, "ring outer inclusive")
	_shape_case(pose, Vector3(276, 0, 200), null, "ring outside")

func _invalid_shapes() -> void:
	for fields in [{"shape": 1}, {"shape": "other"}, {"shape": "lane"},
			{"shape": "lane", "lane_end": "end"}, {"shape": "lane", "lane_end": Vector3(INF, 0, 0)},
			{"shape": "lane", "lane_end": Vector3.ZERO}, {"shape": "lane", "lane_end": Vector3.UP},
			{"shape": "ring"}, {"shape": "ring", "inner": "0.5"}, {"shape": "ring", "inner": NAN},
			{"shape": "ring", "inner": -1.0}, {"shape": "ring", "inner": 0.0},
			{"shape": "ring", "inner": 1.25}, {"shape": "ring", "inner": 2.0}]:
		var pose := _pose()
		pose.merge(fields)
		_shape_case(pose, Vector3(425, 0, -200), null, "reject " + str(fields))
		_check(strike.resolve(_pose(), ORIGIN, player).get("status") == "pending",
			"invalid shape leaves step open")

func _guard(shape: String) -> void:
	for side in [1, -1]:
		strike.reset()
		player.reset()
		player.force_action(2, 3)
		_tick(HunterController.R)
		var stamina: int = player.state.stamina
		var pose := _pose(7)
		pose.impact = 20
		pose.shape = shape
		pose.center = Vector3(0, 0, side)
		if shape == "lane":
			# The start and closest point are on opposite sides of the guard.
			pose.center = Vector3(3, 0, -2) * side
			pose.lane_end = Vector3(-3, 0, 4) * side
		elif shape == "ring":
			pose.center = Vector3(0.75, 0, 0.75) * side
			pose.inner = 0.75
		player.state.position = Vector3.ZERO
		var hit: Dictionary = strike.resolve(pose, Vector3.ZERO, player)
		var front: bool = side == 1
		_check(hit.get("status") == ("guarded" if front else "pending") and hit.get("impact") == 20,
			"%s guard direction %d" % [shape, side])
		_check(player.state.hp == 100 and player.state.stamina == stamina, "guard deferred")
		if front:
			_check(strike.resolve(_pose(8), Vector3.ZERO, player) == {}, "ignore guarded duplicate")
		var result := _tick(HunterController.R)
		_check(result.hp == (95 if front else 80) and result.stamina == (stamina - 100 if front else stamina),
			"controller applies chip and cost only from front")
		_check(result.events.any(func(e): return e.event == "player_guard") == front,
			"real guard feedback")
		if not front:
			_check(result.recovery == "down" and result.yaw == (0 if shape == "disk" else 8192),
				shape + " knockback uses contact source")
		if front:
			player.state.position = Vector3.ZERO
			_check(player.attack_collision_allowed() and strike.resolve(pose, Vector3.ZERO, player) == {},
				"guard consumes the step")
			_check(strike.resolve(_pose(8), Vector3.ZERO, player).get("step_id") == 8,
				"retry when guarded queue drains")

func _evade(shape: String) -> void:
	strike.reset()
	player.reset()
	player.toggle_weapon()
	for i in 75:
		_tick()
	_tick(HunterController.CROSS)
	_tick()
	var pose := _pose(3)
	pose.shape = shape
	pose.radius = 10.0
	if shape == "lane":
		pose.center = Vector3(0, 0, -12)
		pose.lane_end = Vector3(0, 0, 6)
	elif shape == "ring":
		pose.center = Vector3(4, 0, 0)
		pose.inner = 1.0
	_check(not player.attack_collision_allowed(), "real roll window")
	for i in 12:
		if player.attack_collision_allowed():
			break
		_check(strike.resolve(pose, Vector3.ZERO, player) == {}, "evade tick %d" % i)
		_tick()
	_check(player.state.hp == 100 and player.attack_collision_allowed(), "roll window expires")
	_check(strike.resolve(pose, Vector3.ZERO, player).get("status") == "pending", shape + " retry after evade")
	_check(_tick().hp == 80, "roll tail vulnerable")
	_check(strike.resolve(pose, Vector3.ZERO, player) == {}, shape + " consumed only once")
	strike.reset()
	_check(strike.resolve(pose, Vector3.ZERO, player).get("status") == "pending", shape + " reset")

func _rejected() -> void:
	strike.reset()
	player.reset()
	var pose := _pose(4)
	_check(strike.resolve(pose, Vector3.ZERO, null) == {}, "no player")
	_check(strike.resolve(pose, Vector3.ZERO, HunterController.new()) == {}, "unconfigured player")
	_check(strike.resolve(pose, Vector3(INF, 0, 0), player) == {}, "nonfinite origin")
	for key in pose:
		var missing := pose.duplicate()
		missing.erase(key)
		_check(strike.resolve(missing, Vector3.ZERO, player) == {}, "missing " + key)
	for pair in [["stage", 1], ["center", 0], ["center", Vector3(NAN, 0, 0)], ["radius", -1.0],
			["radius", 0.0], ["radius", INF], ["radius", NAN], ["radius", "1"],
			["damage", -1], ["damage", 1.5], ["impact", -1], ["impact", 256],
			["impact", "10"], ["step_id", -1], ["step_id", 4.5]]:
		var invalid := pose.duplicate()
		invalid[pair[0]] = pair[1]
		_check(strike.resolve(invalid, Vector3.ZERO, player) == {}, "invalid " + str(pair))
	player.state.air280 = 1
	_check(player.attack_collision_allowed() and strike.resolve(pose, Vector3.ZERO, player) == {},
		"airborne even without evade window")
	player.state.air280 = 0
	player.state.position = Vector3(0, 100, 0)
	_check(strike.resolve(pose, Vector3.ZERO, player) == {}, "feet above floor")
	player.state.position = Vector3(NAN, 0, 0)
	_check(strike.resolve(pose, Vector3.ZERO, player) == {}, "nonfinite player")
	player.state.position = Vector3.ZERO
	_check(player.queue_incoming(5, 0, 0) == {"status": "pending"}, "no rejected hit queued")
	_check(strike.resolve(pose, Vector3.ZERO, player) == {}, "duplicate is not a new contact")
	_check(_tick().hp == 95, "existing queue preserved")
	player.state.position = Vector3.ZERO
	pose.damage = 95
	pose.impact = 255
	_check(strike.resolve(pose, Vector3.ZERO, player).get("status") == "pending", "retry after duplicate")
	_check(_tick().hp == 0 and player.is_dead(), "controller owns lethal damage")
	_check(strike.resolve(_pose(5), Vector3.ZERO, player) == {}, "dead hunter")
