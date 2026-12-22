extends SceneTree

const Animator = preload("res://scripts/hunter_animator.gd")
const Controller = preload("res://scripts/hunter_controller.gd")
const View = preload("res://scripts/hunter_view.gd")
const Results = preload("res://tests/results_writer.gd")
var animator := Animator.new()
var controller := Controller.new()
var view := View.new()
var checks := 0
var failures: Array[String] = []
var samples: Array[Dictionary] = []
var half_step_max: Dictionary = {}
var previous := Transform3D.IDENTITY
var last_clip := 0

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures.append(label)
	return ok

func _initialize() -> void:
	if _check(animator.load_data(), "load"):
		controller.configure(animator)
		controller.tick(0, 0, 0)
		if _check(view.configure(animator), "configure"):
			_sequence("stand", [1002, 1001, 1003, 1])
			_sequence("move", [1431, 1401])
			_sequence("tap", [1431, 1410, 1428])
			_sequence("stow", [1002, 1001, 1004, 1017])
			_sequence("guard", [1412])
			_sequence("raised", [1002, 1001, 1412])
			_subframes()
			_guard_recovery()
	view.free()
	var written := Results.write("draw_handoff_results.json", {
		"checks": checks, "failures": failures, "samples": samples, "half_step_max_deg": half_step_max})
	quit(0 if written and failures.is_empty() else 1)

func _sequence(name: String, expected: Array) -> void:
	controller.reset()
	var moving := name in ["move", "tap"]
	var speed := 127 if moving else 0
	for i in range(12):
		controller.tick(0, speed, 0)
	view.sync(controller.state, animator)
	previous = view.weapon_pose[0]
	last_clip = controller.state.primary
	if not moving and name != "guard":
		controller.toggle_weapon()
	var seen := []
	for i in range(100):
		var held := Controller.TRIANGLE if moving and (name == "move" or i == 0) else 0
		if name == "guard":
			held = Controller.R | Controller.TRIANGLE
		if name == "raised" and i >= 36:
			held = Controller.R
		if name == "stand" and i == 36:
			controller.toggle_weapon()
		if name == "stow" and i >= 36:
			speed = 127
			held = Controller.SQUARE if i == 50 else 0
		var state := controller.tick(held, speed, 0)
		var clip: int = state.primary
		if clip != last_clip:
			seen.append(clip)
		_sample(name, clip, animator._previous_frames[0])
		last_clip = clip
		var limit := 54 if name == "stow" else 22 if clip == 1412 else 0
		if clip == expected.back() and not seen.is_empty() and animator._previous_frames[0] >= limit:
			break
	_check(seen == expected, name + " clips: " + str(seen))

func _subframes() -> void:
	for clip in [1002, 1431, 1410, 1003, 1017, 1412]:
		if clip == 1412:
			controller.reset()
			controller.tick(0, 0, 0)
		if not _check(animator.set_animation(clip, 3 if clip == 1412 else 0, 0), "subframes %d" % clip):
			continue
		if clip == 1412:
			animator.tick(0.5) # The guard has two blend samples at t=0.
		var end := 22 if clip == 1412 else int(animator.tracks[0].end)
		var peak := 0.0
		for i in range(end * 2 + 1):
			animator.tick(0.5)
			view._build_weapon_pose(animator, clip not in [1003, 1017])
			var mount := view.weapon_pose[0]
			if i > 0:
				var turn := previous.basis.get_rotation_quaternion().angle_to(mount.basis.get_rotation_quaternion())
				peak = maxf(peak, rad_to_deg(turn))
				_check(rad_to_deg(turn) < 15, "%d:%.1f half-step turn %.1f" % [clip, i * 0.5, rad_to_deg(turn)])
			previous = mount
		half_step_max[clip] = peak

func _guard_recovery() -> void:
	controller.reset()
	for i in range(24):
		controller.tick(Controller.R | Controller.TRIANGLE, 0, 0)
	if not _check(controller.guard_incoming(10, 32768, true, true), "small recoil"):
		return
	for i in range(80):
		controller.tick(Controller.R, 0, 0)
		if controller.state.primary == 1412:
			view.sync(controller.state, animator)
			_check(animator._previous_frames[0] == 40 and _gap(view.weapon_pose[0],
				animator.world_pose[14] * view._main_palm) < 1, "guard recovery stays drawn")
			return
	_check(false, "missing guard recovery")

# Local centimetres, independent of camera, actor travel and facing. These
# endpoints cover the 3408 shaft to the guard. test_weapon_grip also checks
# the actual mesh at the forward grip (including z close to 0).
func _gap(mount: Transform3D, palm: Vector3) -> float:
	return palm.distance_to(Geometry3D.get_closest_point_to_segment(palm,
		mount * Vector3(0.4, 0, -68), mount * Vector3(0.4, 0, 0)))

func _sample(name: String, clip: int, t: float) -> void:
	view.sync(controller.state, animator)
	var mount := view.weapon_pose[0]
	var label := "%s %d:%.1f " % [name, clip, t]
	var spine := animator.world_pose[10]
	spine.origin = spine * Vector3(-47, 51, -19)
	var back := spine * view._weapon_locals[0]
	var right := _gap(mount, animator.world_pose[18] * view._support_palm)
	var left := _gap(mount, animator.world_pose[14] * view._main_palm)
	var turn := rad_to_deg(previous.basis.get_rotation_quaternion().angle_to(mount.basis.get_rotation_quaternion()))
	var tail := Vector3(0, 0, -84)
	var tip := Vector3(0, 0, 229)
	var hilt_step := (mount * tail).distance_to(previous * tail)
	var tip_step := (mount * tip).distance_to(previous * tip)
	samples.append({"route": name, "clip": clip, "t": t, "right_cm": right, "left_cm": left,
		"turn_deg": turn, "hilt_step_cm": hilt_step, "tip_step_cm": tip_step})
	_check(turn < 45 and hilt_step < 60 and tip_step < 150, label + "no single-tick snap")
	_check(is_equal_approx(mount.basis.determinant(), 0.512), label + "rigid scale")
	if clip == 1002 and t <= 6 or clip == 1003 and t >= 40 or clip == 1017 and t >= 46:
		_check(mount.is_equal_approx(back), label + "seated on back")
	if clip == 1412:
		_check(turn < 40 and tip_step < 135, label + "guard stays slower than the full draw")
		if name == "guard" and t == 0:
			_check(mount.is_equal_approx(back), label + "start from back")
		if name == "guard" and t in [6.0, 8.0]:
			_check(right < 1 and left > 15, label + "guard right hand first")
		if name == "raised" or t >= 10:
			_check(left < 1, label + "guard grip")
	if clip == 1002 and t >= 12 and t <= 34 or clip == 1431 and t >= 4 and t <= 14 or clip == 1410 and t <= 6 \
			or clip == 1003 and t >= 14 and t <= 34 or clip == 1017 and t >= 22 and t <= 40:
		_check(right < 1.0, label + "right palm holds wrap")
		_check(view.grip_error < 0.01 and view.weapon_grip.distance_to(animator.world_pose[18] * view._support_palm) < 1, label + "reported front grip")
		if clip == 1002 and t <= 28 or clip == 1431 and t <= 8:
			_check(left > 15, label + "left hand still free")
	if clip == 1002 and t >= 38 or clip == 1431 and t >= 16 or clip == 1410 and t >= 8 \
			or clip == 1003 and t <= 10 or clip == 1017 and t <= 16:
		_check(left < 1 and right < 2, label + "both hands on wrap")
	if t == 0 or t == 14 or t == 32:
		view.sync(controller.state, animator)
		_check(mount == view.weapon_pose[0], label + "repaint does not advance the handoff")
	previous = mount
