extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const BOTH := HunterController.TRIANGLE | HunterController.CIRCLE
var a := HunterAnimator.new()
var c := HunterController.new()
var b := HunterCombat.new()
var failures: Array[String] = []
var checks := 0
var samples := []
var tip_samples := []
var first_active := -1
var spawns := 0
var end_z := 0.0
var peak_z := 0.0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func start(sub := 1) -> void:
	c.reset()
	c.toggle_weapon()
	for i in 75:
		c.tick(0,0,0)
	if sub != 1:
		c.force_action(1,sub)
	b.reset()
	first_active = -1
	spawns = 0

func step(held: int) -> Dictionary:
	var s := c.tick(held,0,0)
	if s.primary == 1407:
		end_z = s.position.z
		if a._previous_frames[0] == 94.0:
			peak_z = end_z
	b.tick(s,a,-0.048)
	for e in s.events:
		if e.event == "attack_spawn":
			spawns += 1
	for attack in b.attack_events.snapshot().attacks:
		if attack.state == 2 and first_active < 0:
			first_active = s.ticks - 75
			check(is_equal_approx(a._previous_frames[0],80.0), "first active sample at 80: %s" % a._previous_frames[0])
	return s

func instant() -> void:
	for duration in [1,2,3,4,15,36]:
		start()
		for i in 165:
			var s := step(BOTH if i < duration else 0)
			# The pose is the sample before tick advanced s.frame. Measure the
			# unmodified socket, not the skin's breathing or the gel's flex.
			if duration == 1 and s.primary == 1407:
				var frame: float = a._previous_frames[0]
				if frame >= 64 and frame <= 98:
					var tip: Vector3 = a.world_pose[14] * Vector3(0,0,220)
					tip_samples.append({"tick":i+1,"frame":frame,"y_cm":tip.y,"z_cm":tip.z})
		check(c.state.cate == 0, "tap recovery %d" % duration)
		check(first_active == 44 and b.last_damage == 46 and spawns == 1, "instant timing %d: %d" % [duration,first_active])
	check(tip_samples.size() == 18, "unmodified 1407 calibration interval")
	if tip_samples.size() == 18:
		var low: Dictionary = tip_samples[1]
		check(low.frame == 66 and low.y_cm < tip_samples[0].y_cm and low.y_cm < tip_samples[2].y_cm and low.z_cm < 0, "rear windup minimum")
		var high: Dictionary = tip_samples[15]
		check(high.frame == 94 and high.y_cm > tip_samples[14].y_cm and high.y_cm > tip_samples[16].y_cm, "upswing apex")

func charged(sub: int, ticks: int, tier: int, expected: int, release_key: int, auto := false) -> void:
	start(sub)
	for i in 60:
		if step(BOTH).get("upswing_holding",false):
			break
	check(c.upswing.holding, "sub %d enters hold" % sub)
	if not c.upswing.holding:
		return
	var at: Vector3 = c.state.position
	for i in range(1,ticks):
		var s := step(BOTH)
		check(s.frames == [66.0,66.0] and s.position == at and s.root_delta == Vector3.ZERO, "fixed pose and root %d" % i)
	check(first_active == -1 and spawns == 0 and b.hits == 0, "no attack or offset during hold %d" % sub)
	check(c.upswing.level == tier, "tier after %d ticks" % ticks)
	var release := step(release_key)
	var rows: Array = release.events.filter(func(e): return e.event == "attack_spawn")
	check(rows.size() == 1 and rows[0].upswing_tier == tier and rows[0].attack_scale == 100, "one release, byte preserved")
	check(not release.upswing_holding and release.rate > 1.0, "burst begins on release")
	var peak := false
	for i in 120:
		var s := step(BOTH if auto else 0)
		if s.primary == 1407 and a._previous_frames[0] >= 94.0:
			peak = true
			check(s.rate == 1.0, "heavy recovery at %s" % a._previous_frames[0])
	check(peak and c.state.cate == 0, "recover")
	check(first_active == release.ticks - 75 + 5, "five ticks to active")
	check(b.hits == 1 and b.last_damage == expected and spawns == 1, "sub %d damage %d, hits %d, spawns %d" % [sub,b.last_damage,b.hits,spawns])
	samples.append({"sub":sub,"ticks":ticks,"tier":tier,"damage":b.last_damage,"auto":auto,"first_active":first_active})

func custom_rules() -> void:
	c.upswing.rules = c.upswing.rules.duplicate()
	c.upswing.rules.hold_frame_time = 1.2
	c.upswing.rules.peak_frame_time = 1.6
	c.upswing.rules.tier_seconds = Vector3(0.2,0.4,0.6)
	c.upswing.rules.swing_speed = 1.5
	c.upswing.rules.continuous_power = true
	start()
	for i in 65:
		step(BOTH)
		if c.upswing.ticks == 3:
			break
	check(c.state.frame == 72 and c.upswing.level == 0, "adjustable hold")
	var release := step(0)
	check(release.rate == 1.5, "adjustable burst begins at Inspector speed")
	var recovered := false
	for i in 25:
		var s := step(0)
		if a._previous_frames[0] == 96:
			recovered = s.rate == 1.0
	check(recovered, "adjustable recovery")
	check(b.hits == 1 and b.last_damage == 56, "halfway to first tier: 46 * 1.225")
	start()
	for i in 55:
		step(0 if i == 6 else BOTH)
	check(first_active == 44 and spawns == 1 and not c.upswing.holding, "repress cannot rearm")

func routes() -> void:
	for sub in [9,10,11,12]:
		start(sub)
		for i in 170:
			step(0)
		var tap: Vector3 = c.state.position
		charged(sub,45,3,128,0)
		check(c.state.position.distance_to(tap) < 0.001,
			"sub %d displacement %s vs %s" % [sub,c.state.position,tap])

func _initialize() -> void:
	check(a.load_data() and b.configure(a.data.combat), "load")
	c.configure(a)
	instant()
	var instant_z := end_z
	var instant_peak := peak_z
	start()
	for i in 55:
		step(BOTH)
	check(c.state.frame == 66 and first_active == -1 and b.hits == 0, "holding both keys must not swing, offset or damage")
	if c.get("upswing") != null:
		charged(1,11,0,46,0)
		charged(1,12,1,66,HunterController.TRIANGLE)
		charged(1,27,2,92,HunterController.CIRCLE)
		charged(1,45,3,128,0)
		check(absf(peak_z - instant_peak) < 0.001, "peak displacement %s vs %s" % [peak_z,instant_peak])
		check(absf(end_z - instant_z) < 0.001, "final displacement %s vs %s" % [end_z,instant_z])
		charged(1,60,3,128,BOTH,true)
		routes()
		start()
		for i in 63:
			step(BOTH)
		c.queue_incoming(20,40,0)
		var interrupted := step(0)
		check(c.is_recovering() and not interrupted.upswing_holding and interrupted.rate == 1.0, "incoming cancels")
		for i in 60:
			step(0)
		check(b.hits == 0 and spawns == 0, "no phantom attack")
		custom_rules()
	var written := Results.write("upswing_results.json",{"checks":checks,"failures":failures,"samples":samples,"tip_samples":tip_samples})
	quit(0 if written and failures.is_empty() else 1)
