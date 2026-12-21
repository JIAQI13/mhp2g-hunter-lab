extends Node

var lab: Node3D
var checks: Array[String] = []
var failures: Array[String] = []
var captures: Array[String] = []
var metrics: Dictionary = {}
var history: Array[Dictionary] = []
var directory: String
var measured_steps := 0
var frame_times: Array[float] = []
var action_times: Array[float] = []
var sim_times: Array[float] = []
var view_times: Array[float] = []

func _ready() -> void:
	lab = get_parent()
	directory = preload("res://tests/result_output.gd").path("res://screenshots/giant-player-20261019/captures").get_base_dir()
	_run.call_deferred()

func check(label: String, ok: bool) -> void:
	checks.append(label)
	if not ok:
		failures.append(label)
		print("ASSERT FAIL: ", label)

func key(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	await get_tree().process_frame

func step(count: int = 1) -> void:
	for i in range(count):
		var start := Time.get_ticks_usec()
		lab.advance_tick()
		history.append_array(lab.session.events.duplicate(true))
		lab._update_camera()
		lab._update_hud()
		await get_tree().process_frame
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
		measured_steps += 1
		if measured_steps > 120:
			var ms := (Time.get_ticks_usec() - start) / 1000.0
			frame_times.append(ms)
			sim_times.append(lab.sim_us / 1000.0)
			view_times.append(lab.view_us / 1000.0)
			if lab.session.local_controller.state.cate == 1:
				action_times.append(ms)

func settle() -> void:
	for i in range(400):
		if lab.session.local_controller.state.cate == 0 and lab.session.local_controller.state.sub == 0 and not lab.session.local_controller.is_recovering():
			return
		await step()

func tap(code: int) -> void:
	await key(code, true)
	await step()
	await key(code, false)
	await step()

func orbit_mouse(dx: float, dy: float = 0.0) -> void:
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_RIGHT
	var viewport_transform := get_viewport().get_final_transform()
	button.position = viewport_transform * get_viewport().get_visible_rect().get_center()
	button.pressed = true
	Input.parse_input_event(button)
	await get_tree().process_frame
	var motion := InputEventMouseMotion.new()
	motion.position = button.position
	motion.relative = viewport_transform.basis_xform(Vector2(dx, dy))
	Input.parse_input_event(motion)
	await get_tree().process_frame
	button.pressed = false
	Input.parse_input_event(button)
	await get_tree().process_frame
	lab._update_camera()

func capture(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	await RenderingServer.frame_post_draw
	var path := directory.path_join(label + ".png")
	get_viewport().get_texture().get_image().save_png(path)
	captures.append(ProjectSettings.globalize_path(path))

# Only environment fixtures change: never force source actions, frames, HP or charge.
func quiet_monster() -> void:
	lab.session.monster.phase = "recover"
	lab.session.monster.remaining = 10000
	lab.session.monster.position = lab.session.players[lab.selected].position + Vector3(0, 0, 4.5)
	lab.session.monster.direction = Vector3(0, 0, 1)

func reset_fixture() -> void:
	await tap(KEY_R)
	quiet_monster()
	history.clear()

func stats(values: Array[float]) -> Dictionary:
	var total := 0.0
	for value in values: total += value
	values.sort()
	return {"frames":values.size(), "mean":total / values.size(), "p95":values[ceili(values.size() * 0.95) - 1]}

func _run() -> void:
	await get_tree().process_frame
	lab.set_process(false)
	# Native window creation/resize must settle before converting synthetic mouse units.
	var previous_transform := get_viewport().get_final_transform()
	var stable_frames := 0
	for i in range(30):
		await get_tree().process_frame
		var current_transform := get_viewport().get_final_transform()
		stable_frames = stable_frames + 1 if current_transform == previous_transform else 0
		previous_transform = current_transform
		if i >= 9 and stable_frames >= 3:
			break
	check("actual default configured entry no scene override", lab.scene_file_path == "res://giant_boar_lab.tscn" and ProjectSettings.get_setting("application/run/main_scene") == lab.scene_file_path)
	check("default player0 real unchanged class plus15 bots", lab.selected == 0 and lab.session.controlled == 0 and lab.session.local_controller is HunterController and lab.session.players.size() == 16)
	check("default full16 GPU original meshes", not lab.reduced and lab.hunter_views.all(func(v): return v is GiantHunterView and v._instances.size() == 7))
	check("no network request/key owner", lab.find_children("*", "HTTPRequest", true, false).is_empty())
	check("original camera numbers and extended far plane", is_equal_approx(lab.camera_distance, 8.8) and is_equal_approx(lab.camera_angle, 1.15) and is_equal_approx(lab.camera_elevation, 0.28) and lab.camera.fov == 48 and is_equal_approx(lab.camera.near, 0.1) and lab.camera.far == 250 and is_equal_approx(lab.camera.h_offset, 0.3))
	check("default original stage textures and matching arena extent", lab.stage_view.data.stage_id == 8 and lab.stage_view.ground_half_extent == lab.session.LIMIT and lab.stage_view.visual_mesh.mesh.get_surface_count() == 3 and lab.stage_view.floor_body.collision_layer == 1)
	check("debug markers and roster never cover armor by default", not lab.debug_visible and not lab.player_label.visible and not lab.roster.visible and lab.markers.all(func(marker): return not marker.visible))
	var textures_bound := true
	for view in lab.hunter_views:
		for part in range(7):
			var material: ShaderMaterial = view._instances[part].material_override
			textures_bound = textures_bound and material.get_shader_parameter("skin_texture").resource_path == view.appearance.parts[part].texture.path and material.get_shader_parameter("bones").size() == 25 and material.get_shader_parameter("bind_inverse").size() == 25
	check("all112 viewport materials bind original7 textures and25 bone transforms", textures_bound)
	var player_start: Vector3 = lab.session.players[0].position
	var pig_start: Vector3 = lab.session.monster.position
	var viewport_size := get_viewport().get_visible_rect().size
	var pig_screen: Vector2 = lab.camera.unproject_position(pig_start + Vector3.UP * 2.0)
	check("spawn preserves safe spacing and pig visible in original camera", player_start.distance_to(pig_start) > 15 and not lab.camera.is_position_behind(pig_start) and Rect2(Vector2.ZERO, viewport_size).has_point(pig_screen))
	await capture("default_player_start")
	await orbit_mouse(20, 30)
	metrics.mouse_axes = {"angle":lab.camera_angle,"elevation":lab.camera_elevation,"viewport_transform":str(get_viewport().get_final_transform())}
	check("mouse axes and exact main sensitivity", is_equal_approx(lab.camera_angle, 1.15 - 20 * 0.006) and is_equal_approx(lab.camera_elevation, 0.28 + 30 * 0.004))
	lab.reset_camera()
	lab.session.paused = true
	Input.action_press("lab_look_right", 1.0)
	Input.action_press("lab_look_down", 1.0)
	var look := Input.get_vector("lab_look_left", "lab_look_right", "lab_look_up", "lab_look_down", 0.18)
	lab._process(0.1)
	Input.action_release("lab_look_right")
	Input.action_release("lab_look_down")
	check("right stick radial deadzone and diagonal speed match main", is_equal_approx(lab.camera_angle, 1.15 - look.x * 0.2) and is_equal_approx(lab.camera_elevation, 0.28 + look.y * 0.1) and look.length() <= 1.0)
	lab.session.paused = false
	lab.reset_camera()
	await tap(KEY_B)
	check("real B explicitly opens wide spectate camera", lab.selected == -1 and is_equal_approx(lab.camera_distance, 34.0))
	await capture("manual_spectate_map")
	await tap(KEY_B)
	check("real B returns player0 close camera", lab.selected == 0 and is_equal_approx(lab.camera_distance, 8.8))
	await step(10)
	check("idle player never AI moves or attacks", lab.session.players[0].attacks == 0 and lab.session.local_controller.state.cate == 0)
	await reset_fixture()
	var before: Vector3 = lab.session.players[0].position
	await key(KEY_D, true)
	await step(12)
	await key(KEY_D, false)
	await step(12)
	check("actual WASD camera relative source root motion", lab.session.players[0].position.distance_to(before) > 0.3)
	check("source controller once per tick", lab.session.controller_steps == lab.session.tick_id and lab.session.local_controller.state.ticks == lab.session.tick_id)
	var point: Vector3 = lab.camera_focus()
	var expected_offset: Vector3 = Vector3(sin(lab.camera_angle) * cos(lab.camera_elevation), sin(lab.camera_elevation), cos(lab.camera_angle) * cos(lab.camera_elevation)) * lab.camera_distance
	check("camera follows original player focus and orbit geometry", lab.camera.position.distance_to(point + expected_offset) < 0.001 and lab.camera.global_basis.z.dot(expected_offset.normalized()) > 0.9999)
	var moved: Vector3 = lab.session.players[0].position - before
	check("actual D source motion is screen right not mirrored", moved.dot(Vector3(cos(lab.camera_angle), 0, -sin(lab.camera_angle))) > 0.3)
	await capture("player_move")
	await reset_fixture()
	for i in range(8):
		var wheel := InputEventMouseButton.new()
		wheel.button_index = MOUSE_BUTTON_WHEEL_UP
		wheel.pressed = true
		Input.parse_input_event(wheel)
		await get_tree().process_frame
	check("wheel matches original0.4m zoom step", is_equal_approx(lab.camera_distance, 5.6))
	await tap(KEY_DOWN)
	check("arrow down zooms out with same step", is_equal_approx(lab.camera_distance, 6.0))
	await tap(KEY_UP)
	check("arrow up zooms in with same step", is_equal_approx(lab.camera_distance, 5.6))
	await tap(KEY_Q)
	await step(60)
	check("Q real input draws sword", lab.session.local_controller.is_drawn())
	await key(KEY_J, true)
	var reached := false
	for i in range(220):
		await step()
		if lab.session.local_controller.state.charge >= 80:
			reached = true
			break
	check("held J reaches level3 without forced state", reached and lab.session.local_controller.charge_level(lab.session.local_controller.state.charge) == 3)
	lab.session.monster.position = lab.session.players[0].position + Vector3(0, 0, 3.0)
	lab.session.monster.direction = Vector3.RIGHT
	await capture("charge_level3")
	await key(KEY_J, false)
	await step(85)
	check("release real spawn record93 scale130", history.any(func(e): return e.event == "attack_spawn" and e.record == 93 and e.attack_scale == 130))
	metrics.release_contacts = history.filter(func(e): return e.event == "hunter_hit" and e.identity == 0)
	check("real AttackEvents contact and damage143 once", history.filter(func(e): return e.event == "hunter_hit" and e.identity == 0 and e.get("record") == 93 and e.damage == 143).size() == 1)
	check("controller sole HP mirrored by session", lab.session.players[0].hp == lab.session.local_controller.state.hp)
	await orbit_mouse(300)
	await capture("charge_release143")
	await orbit_mouse(-300)
	await step(60)
	await tap(KEY_K)
	await step(12)
	check("K real source sweep record2", history.any(func(e): return e.event == "attack_spawn" and e.record == 2))
	await step(26)
	await key(KEY_J, true)
	await key(KEY_K, true)
	await step(6)
	await key(KEY_J, false)
	await key(KEY_K, false)
	check("real sweep window chains to uppercut", lab.session.local_controller.state.cate == 1 and HunterController.UPS.has(int(lab.session.local_controller.state.sub)))
	await step(100)
	check("J+K real uppercut record1", history.any(func(e): return e.event == "attack_spawn" and e.record == 1))
	await step(120)
	await settle()
	await tap(KEY_U)
	await step(60)
	check("U real sheath", not lab.session.local_controller.is_drawn())
	await tap(KEY_Q)
	await step(60)
	await tap(KEY_SPACE)
	check("Space real roll collision window", not lab.session.local_controller.attack_collision_allowed())
	var hp: int = lab.session.players[0].hp
	var p: Vector3 = lab.session.players[0].position
	lab.session.sweep_charge(p - Vector3(0, 0, 10), p + Vector3(0, 0, 10))
	check("roll evades sweep without spending dedup identity", lab.session.players[0].hp == hp and not lab.session.charge_hits.has(0))
	await capture("roll_evade")
	await step(70)
	await key(KEY_SHIFT, true)
	await step(12)
	check("Shift real guard", lab.session.local_controller.state.cate == 2)
	p = lab.session.players[0].position
	var facing := Vector3(sin(lab.session.players[0].yaw), 0, cos(lab.session.players[0].yaw))
	lab.session.monster.direction = -facing
	lab.session.sweep_charge(p + facing * 10, p - facing * 10)
	check("pending guarded damage cannot be dropped by spectate", not lab.possess(-1))
	await step()
	check("qualified guard chip7 not launch", lab.session.players[0].hp == hp - 7 and lab.session.players[0].mode == "ground" and history.any(func(e): return e.event == "player_guard" and e.applied_damage == 7))
	var old_orbit: float = lab.camera_angle
	await orbit_mouse(-300)
	check("actual right mouse drag rotates follow camera", lab.camera_angle > old_orbit + 0.5)
	await capture("guard_chip7")
	await orbit_mouse(300)
	await key(KEY_SHIFT, false)
	await step(90)
	await reset_fixture()
	hp = lab.session.players[0].hp
	p = lab.session.players[0].position
	lab.session.sweep_charge(p - Vector3(0, 0, 10), p + Vector3(0, 0, 10))
	await key(KEY_D, true)
	await key(KEY_J, true)
	await step()
	check("launch consumes source damage once hp152", lab.session.players[0].hp == hp - 28 and lab.session.players[0].mode == "air" and lab.session.local_controller.state.hp == hp - 28)
	var velocity: Vector3 = lab.session.players[0].velocity
	before = lab.session.players[0].position
	await step()
	check("air input cannot teleport source floor", lab.session.players[0].position.y > 0 and absf(lab.session.players[0].position.x - before.x - velocity.x / 30.0) < 0.001)
	await step(12)
	var airborne_focus: Vector3 = lab.session.players[0].position + Vector3.UP * 1.6 + (lab.boar_view.position - lab.session.players[0].position).limit_length(6) * 0.35
	check("airborne follow preserves source focus without automatic zoom", lab.camera_focus().distance_to(airborne_focus) < 0.0001 and is_equal_approx(lab.camera_distance, 8.8))
	await orbit_mouse(300)
	await capture("player_launched")
	await orbit_mouse(-300)
	check("cannot transfer launch ownership midair", not lab.possess(1))
	await key(KEY_D, false)
	await key(KEY_J, false)
	await step(130)
	check("landing keeps original damage recovers control", lab.session.players[0].landings == 1 and lab.session.players[0].mode == "ground" and lab.session.players[0].hp == hp - 28 and not lab.session.local_controller.is_recovering())
	await capture("player_landed")
	before = lab.session.players[0].position
	await key(KEY_D, true)
	# Original 1.15rad camera requires the source turn before root-motion travel.
	await step(24)
	await key(KEY_D, false)
	check("after landing can move again", lab.session.players[0].position.distance_to(before) > 0.3)
	await reset_fixture()
	lab.session.monster.position = lab.session.players[0].position - Vector3(0, 0, 10)
	lab.session.monster.phase = "windup"
	await key(KEY_S, true)
	await key(KEY_SHIFT, true)
	await step(12)
	check("real sheathed danger sprint", lab.session.local_controller.state.sub == 32 and lab.session.local_controller.danger_enabled)
	await tap(KEY_SPACE)
	check("real Space danger sprint enters dive", lab.session.local_controller.state.sub == 68 and lab.session.local_controller.state.air280 == 2)
	await step(25)
	await capture("player_dive")
	await key(KEY_S, false)
	await key(KEY_SHIFT, false)
	await step(160)
	check("source dive returns flat ground", lab.session.local_controller.state.air280 == 0 and lab.session.players[0].position.y == 0)
	await tap(KEY_R)
	check("restart retains selected player identity and original camera", lab.selected == 0 and lab.session.controlled == 0 and is_equal_approx(lab.camera_distance, 8.8) and is_equal_approx(lab.camera_angle, 1.15) and is_equal_approx(lab.camera_elevation, 0.28))
	await tap(KEY_TAB)
	check("Tab transfers HP/control to next living actor", lab.selected == 1 and lab.session.controlled == 1 and lab.session.local_controller.state.hp == lab.session.players[1].hp)
	await tap(KEY_R)
	check("restart retains newly possessed identity", lab.selected == 1 and lab.session.controlled == 1)
	quiet_monster()
	# Lethal contact through the controller boundary, no source-state HP edit.
	lab.session.local_controller.queue_incoming(1000, 28, 0)
	await step(90)
	check("dead controlled hunter never becomes AI", lab.selected == 1 and lab.session.controlled == 1 and lab.session.local_controller.is_dead() and lab.session.players[1].hp == 0)
	metrics.full16_player_loop = {"warmup_frames":120, "frame_ms":stats(frame_times), "greatsword_frame_ms":stats(action_times), "sim_ms":stats(sim_times), "view_ms":stats(view_times), "note":"one source tick per GPU display frame, complete input scenarios; excludes PNG/input-event frames and startup, includes test event observation"}
	metrics.controller_steps = lab.session.controller_steps
	metrics.renderer = RenderingServer.get_current_rendering_method()
	metrics.device = RenderingServer.get_video_adapter_name()
	var output := FileAccess.open(preload("res://tests/result_output.gd").path("res://tests/giant_player_results.json"), FileAccess.WRITE)
	output.store_string(JSON.stringify({"checks":checks,"failures":failures,"metrics":metrics,"screenshots":captures,"fixtures":"monster position/phase and lethal incoming only; all player actions via Input.parse_input_event"}, "\t"))
	print("GIANT PLAYER ", checks.size(), " checks / ", failures.size(), " failures; ", JSON.stringify(metrics))
	get_tree().quit(0 if failures.is_empty() else 1)
