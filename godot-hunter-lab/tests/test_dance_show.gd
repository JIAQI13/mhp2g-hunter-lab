extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const SHOW := "res://scripts/dance_show.gd"
var checks := 0
var failures: Array[String] = []

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok and failures.size() < 20:
		failures.append(why)

func _initialize() -> void:
	check(ResourceLoader.exists(SHOW), "missing advanced dance")
	if failures.is_empty():
		exercise(load(SHOW))
	var ok := Results.write("dance_show_results.json", {"checks":checks, "failures":failures})
	quit(0 if ok and failures.is_empty() else 1)

func exercise(show: Script) -> void:
	var previous: Dictionary = show.sample(0)
	var attacks := []
	var drift := 0.0
	for t in 1080:
		var p: Dictionary = show.sample(t)
		var part := floori(t / 180.0) % 3
		var mode: String = ["moon", "side", "spin"][part]
		var local := t % 180
		var single: Dictionary = show.sample(local, mode)
		check(p.move == mode and p.tick == t, "selection %d" % t)
		check(p.stage == single.stage and p.center == single.center, "practice geometry %d" % t)
		check(p.step_id >= previous.step_id and p.progress >= 0 and p.progress <= 1, "event clock %d" % t)
		if p.stage == "active" and previous.stage != "active":
			attacks.append(t)
			check(previous.stage == "windup" and previous.step_id == p.step_id, "unwarned %d" % t)
		check(p.left.distance_to(p.right) >= 1.60, "crossed feet %d" % t)
		check(minf(p.left.y,p.right.y) >= 0 and minf(p.left.y,p.right.y) < 0.001, "no grounded pad %d" % t)
		check(absf(previous.weight - p.weight) < 0.26 and p.weight > 0 and p.weight < 1, "weight jumps %d" % t)
		for foot in ["left","right"]:
			check(p[foot].is_equal_approx(single[foot]), "practice pose %d" % t)
			check(p[foot].distance_to(previous[foot]) < 0.92, "foot teleport %d" % t)
			check(absf(p[foot+"_pitch"] - previous[foot+"_pitch"]) < 8.0, "heel snap %d" % t)
			check(absf(angle_difference(previous.yaw, p.yaw)) < 0.27, "turn snap %d" % t)
		if local >= 144:
			check(p.stage == "recovery" and p.punish, "real cooldown %d" % t)
		if part == 0 and local < 96:
			var slide := "right" if local % 48 < 24 else "left"
			var anchor := "left" if slide == "right" else "right"
			check(p[anchor].is_equal_approx(previous[anchor]), "moon anchor %d" % t)
			if p[slide].z - previous[slide].z > 0.001:
				check(p[slide+"_pitch"] < 1 and p[anchor+"_pitch"] > 19, "slide on wrong foot %d" % t)
				check(p.weight > 0.8 if slide == "right" else p.weight < 0.2, "unsupported glide %d" % t)
			check(p.shape == "lane" and p.center.x == p.lane_end.x and p.lane_end.z > p.center.z, "lane %d" % t)
		if part == 1 and p.stage == "active":
			check(p.shape == "disk" and p.center.is_equal_approx(p[p.foot]), "separate sweep %d" % t)
			drift += p.center.distance_to(previous.center)
		if part == 2 and local < 100:
			check(p.right.is_equal_approx(Vector3(0.82,0,-1.28)), "pivot skid %d" % t)
			check(p.shape == "ring" and p.inner > 1.5 and p.radius > 4, "no safe eye %d" % t)
		if part == 2 and local == 100:
			check(is_equal_approx(p.yaw, 2.0*TAU), "two turns before inward strike")
		if local == 0:
			check(p.left.is_equal_approx(previous.left) and p.right.is_equal_approx(previous.right), "seam %d" % t)
		previous = p
	check(drift > 13, "sweep should travel rather than pulse in place")
	check(attacks.size() == 24, "two cycles of 5+4+3 attacks: %s" % [attacks])
	for mode in ["moon","side","spin"]:
		var first: Dictionary = show.sample(0,mode)
		var looped: Dictionary = show.sample(180,mode)
		check(looped.step_id > first.step_id and looped.left == first.left and looped.move == mode, "practice loop " + mode)
