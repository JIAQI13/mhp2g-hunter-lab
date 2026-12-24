extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const PATH := "res://scripts/dance_steps.gd"
var checks := 0
var failures: Array[String] = []

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok and failures.size() < 20:
		failures.append(message)

func _initialize() -> void:
	check(ResourceLoader.exists(PATH), "missing dance timeline")
	if failures.is_empty():
		exercise(load(PATH))
	var ok := Results.write("dance_steps_results.json", {"checks": checks, "failures": failures})
	quit(0 if ok and failures.is_empty() else 1)

func exercise(steps: Script) -> void:
	var previous: Dictionary = steps.sample(0)
	var landings := []
	var signs := [-1, -1, -1, 1, 1, 1]
	var depths := [1.35, 0.0, -1.35, 1.35, 0.0, -1.35]
	var swing_height := 0.0
	var heel := 0.0
	var punish := 0
	for t in steps.PERIOD:
		var pose: Dictionary = steps.sample(t)
		var next: Dictionary = steps.sample(t + steps.PERIOD)
		check(next.step_id == pose.step_id + 6, "unique step ids across cycles")
		next.step_id = pose.step_id
		check(next == pose, "drift at %d" % t)
		var id: int = pose.step_id
		var foot := "right" if id % 2 == 0 else "left"
		var other := "left" if foot == "right" else "right"
		check(pose.foot == foot and pose.beat == id % 3 + 1, "alternation at %d" % t)
		check(pose[other] == previous[other] and pose[other].y == 0.0, "support slid at %d" % t)
		check(pose.left.distance_to(pose.right) > 1.5, "feet collide at %d" % t)
		check(pose[foot].distance_to(previous[foot]) < 0.55, "jump at %d" % t)
		check(absf(pose.weight - previous.weight) < 0.25, "abrupt weight change at %d" % t)
		check(pose.progress >= 0 and pose.progress <= 1 and pose.dip >= 0 and pose.dip <= 0.42, "bounds at %d" % t)
		if pose.step_id == previous.step_id:
			check(pose.center == previous.center, "telegraph moved at %d" % t)
		if pose.stage == "windup":
			swing_height = maxf(swing_height, pose[foot].y)
			heel = maxf(heel, pose[foot + "_pitch"])
			check(pose.weight > 0.8 if foot == "right" else pose.weight < 0.2, "unsupported swing at %d" % t)
		else:
			check(pose[foot].is_equal_approx(pose.center) and pose.center.y == 0, "land on the mark at %d" % t)
		if pose.stage == "active" and previous.stage == "windup":
			check(swing_height > 0.4 and heel > 12, "lift and point before step %d" % id)
			check(signf(pose.center.x) == signs[id] and is_equal_approx(pose.center.z, depths[id]), "back side front %d" % id)
			landings.append(id)
			swing_height = 0.0
			heel = 0.0
		if pose.beat == 3 and pose.stage == "recovery":
			punish += 1
		previous = pose
	check(landings == [0,1,2,3,4,5], "one landing per step")
	check(punish >= 60, "two punish windows")
	var start: Dictionary = steps.sample(0)
	for key in ["left", "right", "left_pitch", "right_pitch", "weight", "dip"]:
		check(previous[key] == start[key], "cyclic boundary: " + key)
