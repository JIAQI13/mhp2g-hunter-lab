extends SceneTree

const Results = preload("res://tests/results_writer.gd")
var lab: Node3D
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func stick(axis: int, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func forward() -> Vector3:
	var view: Vector3 = -lab.camera.basis.z
	return Vector3(view.x, 0, view.z).normalized()

func follow(mode: String) -> void:
	lab.update_visuals()
	check(forward().dot(lab.actor.basis.z) > 0.999, mode + ": spawn behind hunter")
	check(lab.distance >= 4.0 and lab.distance <= 6.5, mode + ": start at gameplay distance")
	check(lab.camera.is_position_in_frustum(lab.actor.position) and
			lab.camera.is_position_in_frustum(lab.actor.position + Vector3.UP * 1.9), mode + ": full hunter visible")
	var base: Transform3D = lab.camera.transform
	lab.monster.state.position += Vector3(420, 0, -260)
	lab.controller.state.yaw = (lab.controller.state.yaw + 16384) & 65535
	lab.update_visuals()
	check(lab.camera.transform.is_equal_approx(base), mode + ": no target tracking or forced yaw")
	var shift := Vector3(-2.0, 0, 1.5)
	lab.controller.state.position += shift * 100
	lab.update_visuals()
	check(lab.camera.transform.is_equal_approx(base.translated(shift)), mode + ": follow translation exactly")

func controls() -> void:
	var initial: Transform3D = lab.camera.transform
	var right: Vector3 = lab.camera.basis.x
	key(KEY_RIGHT, true)
	lab._process(0.2)
	var idle: Dictionary = lab.input_snapshot()
	check(idle.mag == 0 and idle.held == 0 and idle.bits == 0, "arrows never steer or attack")
	key(KEY_RIGHT, false)
	check(forward().dot(right) > 0.1, "right arrow pans right")
	var turned: Transform3D = lab.camera.transform
	key(KEY_W, true)
	var heading: float = lab.input_snapshot().direction * TAU / 65536.0
	key(KEY_W, false)
	check(Vector3(sin(heading), 0, cos(heading)).dot(forward()) > 0.9999, "W follows camera azimuth")
	stick(JOY_AXIS_LEFT_Y, -1.0)
	check(lab.input_snapshot().direction == roundi(heading * 65536.0 / TAU), "left stick forward matches W")
	stick(JOY_AXIS_LEFT_Y, 0.0)
	stick(JOY_AXIS_RIGHT_X, 0.1)
	lab._process(0.3)
	stick(JOY_AXIS_RIGHT_X, 0.0)
	check(lab.camera.transform.is_equal_approx(turned), "release and stick drift hold angle")
	key(KEY_LEFT, true)
	for i in 12:
		lab._process(1.0 / 60.0)
	key(KEY_LEFT, false)
	check(lab.camera.transform.is_equal_approx(initial), "opposite arrow at different frame rate restores view")
	key(KEY_UP, true)
	lab._process(1.0)
	key(KEY_UP, false)
	check(lab.camera.basis.z.y < -0.05 and lab.camera.position.y > lab.camera.near, "look up above ground")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	for i in 22:
		lab._unhandled_input(wheel)
	lab.update_visuals()
	check(lab.camera.position.y > lab.camera.near, "zooming out cannot go underground")
	key(KEY_DOWN, true)
	lab._process(1.0)
	key(KEY_DOWN, false)
	check(lab.camera.basis.z.y > 0.6 and lab.camera.basis.y.y > 0.1, "down arrow cannot flip the camera")
	var pitch: float = lab.elevation
	stick(JOY_AXIS_RIGHT_Y, -0.75)
	lab._process(0.1)
	stick(JOY_AXIS_RIGHT_Y, 0.0)
	check(lab.elevation < pitch, "right stick looks up")
	lab.panel.show()
	var before: Transform3D = lab.camera.transform
	key(KEY_LEFT, true)
	lab._process(0.1)
	key(KEY_LEFT, false)
	check(lab.camera.transform.is_equal_approx(before), "menu consumes keyboard arrows")
	stick(JOY_AXIS_RIGHT_X, -0.75)
	lab._process(0.1)
	stick(JOY_AXIS_RIGHT_X, 0.0)
	check(forward().dot(right) < -0.05, "menu still allows stick orbit")
	lab.panel.hide()
	check(lab.snapshots.is_empty() and lab.input_snapshot().mag == 0, "camera input queues no hunter commands")

func run() -> void:
	lab = load("res://main.tscn").instantiate()
	root.add_child(lab)
	lab.set_physics_process(false)
	lab.set_process(false)
	follow("training")
	controls()
	lab.set_hunt_mode(true)
	follow("hunt")
	lab.set_hunt_mode(false)
	follow("back to training")
	lab.free()
	var ok := Results.write("follow_camera_results.json", {"checks":checks, "failures":failures})
	quit(0 if ok and failures.is_empty() else 1)
