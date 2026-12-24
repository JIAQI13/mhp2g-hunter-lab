extends SceneTree

const Results := preload("res://tests/results_writer.gd")
const OUT := Vector3(-370, 0, -310)
const FOOT := Vector3(-82, 0, 147)
const TURN := Vector3(100, 0, -160)

# [start, end) in ticks. OUT and FOOT are stick targets in cm, TURN is a direction.
const ROUTE := [
	[0, 25, OUT], [73, 79, FOOT], [79, 84, OUT],
	[502, 540, FOOT], [760, 767, TURN], [767, 805, OUT],
	[1042, 1078, FOOT], [1300, 1306, TURN], [1306, 1338, OUT],
	[1582, 1620, FOOT], [1840, 1846, TURN], [1846, 1879, OUT],
	[2122, 2161, FOOT],
]
var failures: Array[String] = []
var checks := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)

func pad(lab: Node3D, t: int) -> Dictionary:
	var s: Dictionary = lab.controller.state
	for leg in ROUTE:
		if t < leg[0] or t >= leg[1]:
			continue
		var v: Vector3 = TURN if leg[2] == TURN else leg[2] - s.position
		var stick := v.normalized().rotated(Vector3.UP, -lab.orbit)
		var bits := 0
		if absf(stick.x) > 0.18:
			bits |= HunterController.DIR_LEFT if stick.x < 0 else HunterController.DIR_RIGHT
		if absf(stick.z) > 0.18:
			bits |= 0x100000 if stick.z < 0 else 0x400000
		var yaw := roundi(atan2(v.x, v.z) * 65536.0 / TAU) & 65535
		return {"held":0, "mag":127, "direction":yaw, "bits":bits}
	# Draw once, then pre-charge for the return strike of each subsequent moon phrase.
	var charge := t >= 540 and t % 540 >= 32 and t % 540 < 134
	return {"held":HunterController.TRIANGLE if t == 46 or charge else 0, "mag":0, "direction":s.yaw, "bits":0}

func duel(fallback: bool) -> Dictionary:
	var lab := load("res://main.tscn").instantiate() as Node3D
	if fallback:
		lab.foot_glb_path = "res://missing-dance-model.glb"
	root.add_child(lab)
	lab.set_physics_process(false)
	lab.set_process(false)
	lab.reset_dance()
	var hits := []
	var dealt := 0
	var rigged: bool = lab._has_leg_rig()
	check(not fallback or not rigged, "missing rig should select built-in legs")
	check(lab.controller.state.hp == 100 and lab.combat.target_hp == 500 and lab.dance_program == "show", "fresh show")
	for t in 2400:
		if not failures.is_empty() or lab.dance_state != "running":
			break
		var snap: Dictionary = lab.tick_dance(pad(lab,t))
		check(not snap.has("error") and snap.get("ready", false) and lab.dance_tick == t+1
			and lab.dance_pose.move == ["moon", "side", "spin"][floori(t / 180.0) % 3], "dance tick %d" % t)
		for e in lab.combat_events:
			if e.event == "hit":
				check(e.target_identity == "dance_boss" and lab.dance_pose.punish, "counter at %d" % t)
				hits.append([t, e.record, e.applied_damage])
				dealt += int(e.applied_damage)
			check(e.event not in ["incoming_contact", "player_damage"], "unexpected contact %d" % t)
		check(lab.controller.state.hp == 100 and lab.combat.target_hp == 500 - dealt
			and not lab.controller.infinite_stamina, "HP accounting or stamina %d" % t)
	check(lab.dance_state == "victory" and not lab.combat.target_alive and dealt == 500 and lab.dance_tick == 2317
		and hits == [[696,93,143], [1236,93,143], [1776,93,143], [2316,93,71]], "four-hit victory")
	var report := {"rigged":rigged, "hits":hits, "ticks":lab.dance_tick,
		"state":lab.dance_state, "hp":[lab.controller.state.hp,lab.combat.target_hp]}
	lab.free()
	return report

func run() -> void:
	var reports := [duel(false)]
	if failures.is_empty() and reports[0].rigged:
		reports.append(duel(true))
	var ok := Results.write("dance_round_results.json", {"checks":checks, "failures":failures, "rounds":reports})
	quit(0 if ok and failures.is_empty() else 1)
