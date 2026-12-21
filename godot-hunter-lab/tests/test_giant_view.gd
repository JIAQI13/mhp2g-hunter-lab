extends SceneTree

var lab: Node3D
var checks: Array[String] = []
var failures: Array[String] = []
var metrics: Dictionary = {}
var captures: Array[String] = []
var output_directory := "res://screenshots/giant-boar-phase1-20261018"

func _initialize() -> void:
	output_directory = preload("res://tests/result_output.gd").path(output_directory.path_join("captures")).get_base_dir()
	if OS.get_cmdline_user_args().has("--cpu-view"):
		output_directory += "-cpu-reference"
	_run.call_deferred()

func check(label: String, ok: bool) -> void:
	checks.append(label)
	if not ok:
		failures.append(label)
		print("ASSERT FAIL: ", label)

func _run() -> void:
	var start := Time.get_ticks_usec()
	lab = load("res://giant_boar_lab.tscn").instantiate()
	root.add_child(lab)
	lab.set_process(false)
	metrics.cold_scene_load_ms = (Time.get_ticks_usec() - start) / 1000.0
	var low := Vector3(INF, INF, INF)
	var high := Vector3(-INF, -INF, -INF)
	for surface in lab.boar_view.vertices:
		for point in surface:
			low = low.min(point * 4)
			high = high.max(point * 4)
	metrics.giant_standing_geometry_m = {"low": str(low), "high": str(high), "size": str(high - low)}
	metrics.full_skinning = "CPU" if OS.get_cmdline_user_args().has("--cpu-view") else "GPU shared seven meshes"
	print("GIANT GEOMETRY ", JSON.stringify(metrics))
	check("one boar sixteen full original hunters", lab.hunter_views.size() == 16 and lab.boar_view.scale == Vector3.ONE * 4)
	check("full model default", not lab.reduced)
	check("all clocks separate and shared parsed source", is_same(lab.hunter_animators[0].data, lab.hunter_animators[15].data) and not is_same(lab.hunter_animators[0].tracks, lab.hunter_animators[15].tracks))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_directory))
	await _capture("start")
	if not OS.get_cmdline_user_args().has("--cpu-view"):
		await _verify_gpu_geometry()
		check("GPU consumer verification completed", metrics.has("gpu_packed_cpu_max_error_m"))
	check("default source player0 before bot launch fixture", lab.selected == 0 and lab.session.controlled == 0)
	lab.possess(-1)
	# Explicit obstacle-free launch fixture preserves full16 ballistic/render coverage.
	lab.session.monster.direction = lab.session.spawn_rotation * Vector3.BACK
	lab.session.sweep_charge(lab.session.monster.position, lab.session.spawn_rotation * Vector3(0, 0, 20))
	lab.session.monster.phase = "recover"
	lab.session.monster.remaining = 2000
	var frame_start := Time.get_ticks_usec()
	for tick in range(1, 101):
		lab.frame_ms = (Time.get_ticks_usec() - frame_start) / 1000.0
		frame_start = Time.get_ticks_usec()
		lab.advance_tick()
		lab._update_hud()
		await process_frame
		if tick == 24: await _capture("windup")
		if tick == 38: await _capture("multi_hit")
		if tick == 52: await _capture("air")
		if tick == 100: await _capture("landed")
	check("one animation update each owner per fixed tick", lab.boar_view_steps == 100 and lab.view_steps == 1600)
	check("explicit swept fixture all16 launched", lab.session.max_charge_hits == 16 and lab.session.peak_air == 16)
	check("all16 landed once after first charge", lab.session.players.all(func(p): return p.landings == 1))
	for mode in [false, true]:
		await _measure(mode)
	# Real keyboard events route to the selected identity, not a fake HUD selection.
	lab.session.reset()
	lab.possess(-1)
	var key := InputEventKey.new()
	key.keycode = KEY_TAB
	key.pressed = true
	lab._unhandled_key_input(key)
	check("tab selects actual hunter0", lab.selected == 0)
	lab.session.reset()
	lab.session.monster.remaining = 2000 # Environment fixture: allow the source turn before the input checks.
	lab.session.obstacle_position = Vector3(40, 0, 40) # Unobstructed input qualification; P1 tests cover pillar blocking.
	var previous: Vector3 = lab.session.players[0].position
	var movement := InputEventKey.new()
	movement.physical_keycode = KEY_D
	movement.keycode = KEY_D
	movement.pressed = true
	Input.parse_input_event(movement.duplicate())
	await process_frame
	for i in range(48): lab.advance_tick()
	movement.pressed = false
	Input.parse_input_event(movement.duplicate())
	await process_frame
	var screen_right := Vector3(cos(lab.camera_angle), 0, -sin(lab.camera_angle))
	metrics.input_move = {"displacement": str(lab.session.players[0].position - previous), "screen_right_m": (lab.session.players[0].position - previous).dot(screen_right), "held_ticks": 48, "source_action": lab.session.local_controller.observable_action()}
	check("real D key moves authoritative hunter screen right after source turn", (lab.session.players[0].position - previous).dot(screen_right) > 0.3)
	var action := InputEventKey.new()
	action.physical_keycode = KEY_J
	action.keycode = KEY_J
	action.pressed = true
	Input.parse_input_event(action.duplicate())
	await process_frame
	lab.advance_tick()
	action.pressed = false
	Input.parse_input_event(action.duplicate())
	await process_frame
	for i in range(4): lab.advance_tick()
	check("real J key enters source draw action", lab.session.local_controller.is_drawn())
	for i in range(250): lab.advance_tick()
	action.physical_keycode = KEY_SPACE
	action.keycode = KEY_SPACE
	action.pressed = true
	Input.parse_input_event(action.duplicate())
	await process_frame
	lab.advance_tick()
	action.pressed = false
	Input.parse_input_event(action.duplicate())
	await process_frame
	lab.advance_tick() # Source SET is dispatched on the following fixed task.
	check("real Space key starts source roll window", lab.session.local_controller.observable_action() == "evading" and not lab.session.local_controller.attack_collision_allowed())
	var steps: int = lab.view_steps
	key.keycode = KEY_P
	lab._unhandled_key_input(key)
	lab.advance_tick()
	check("pause stops simulation AND all display clocks", lab.session.paused and lab.view_steps == steps)
	var epoch: int = lab.session.generation
	key.keycode = KEY_R
	lab._unhandled_key_input(key)
	check("restart clears input action launch velocity and epochs", lab.session.generation > epoch and lab.session.players[0].velocity == Vector3.ZERO and lab.session.players[0].action_ticks == 0 and lab.session.charge_hits.is_empty())
	var memory_before := Performance.get_monitor(Performance.MEMORY_STATIC)
	for i in range(20):
		lab._unhandled_key_input(key)
		lab.advance_tick()
	metrics.restart_static_growth_bytes = Performance.get_monitor(Performance.MEMORY_STATIC) - memory_before
	check("twenty restarts retain bounded display memory", metrics.restart_static_growth_bytes < 1000000)
	if not OS.get_cmdline_user_args().has("--cpu-view"):
		lab.session.reset()
		lab.possess(-1)
		lab.set_reduced(false)
		lab.accumulator = 0
		await process_frame
		var live_start := Time.get_ticks_usec()
		var old_view_steps: int = lab.view_steps
		var old_boar_steps: int = lab.boar_view_steps
		lab.set_process(true)
		await create_timer(1.7).timeout
		lab.set_process(false)
		check("real scene loop advances fixed30Hz", lab.session.tick_id >= 49 and lab.session.tick_id <= 55)
		check("real loop one boar and16 hunter animation ticks", lab.view_steps - old_view_steps == lab.session.tick_id * 16 and lab.boar_view_steps - old_boar_steps == lab.session.tick_id)
		check("real default loop naturally reaches one pillar stagger", lab.session.wall_contacts == 1 and lab.session.monster.phase == "wall_stagger")
		metrics.live_loop = {"elapsed_s": (Time.get_ticks_usec() - live_start) / 1000000.0, "ticks": lab.session.tick_id, "charge_hits": lab.session.max_charge_hits}
		await _capture("live_air")
	metrics.renderer = RenderingServer.get_current_rendering_method()
	metrics.device = RenderingServer.get_video_adapter_name()
	metrics.driver = RenderingServer.get_current_rendering_driver_name()
	metrics.note = "120 measured display frames AFTER 120 warmup per mode, one30Hz simulation tick per displayed frame; excludes PNG capture and startup; not 120fps/120hunters/network; proxy still ticks16 original animation clocks"
	var output := FileAccess.open(preload("res://tests/result_output.gd").path("res://tests/giant_view_results.json"), FileAccess.WRITE)
	output.store_string(JSON.stringify({"checks": checks, "failures": failures, "metrics": metrics, "screenshots": captures}, "\t"))
	print("GIANT VIEW ", checks.size(), " checks / ", failures.size(), " failures; ", JSON.stringify(metrics))
	lab.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _verify_gpu_geometry() -> void:
	var animator := HunterAnimator.new()
	animator.use_shared_data(lab.hunter_animators[0].data)
	var cpu := HunterView.new()
	cpu.configure_shared(animator, lab.hunter_views[0].appearance)
	var gpu := preload("res://scripts/giant_hunter_view.gd").new()
	gpu.configure_shared(animator, lab.hunter_views[0].appearance)
	check("all sixteen share actual full mesh resources", is_same(lab.hunter_views[0]._instances[0].mesh, lab.hunter_views[15]._instances[0].mesh))
	var vertex_count := 0
	var triangle_count := 0
	for instance in gpu._instances:
		var arrays: Array = instance.mesh.surface_get_arrays(0)
		vertex_count += arrays[Mesh.ARRAY_VERTEX].size()
		triangle_count += arrays[Mesh.ARRAY_INDEX].size() / 3
	check("GPU retains3416vertices3032triangles seven original packs", vertex_count == 3416 and triangle_count == 3032 and gpu._instances.size() == 7)
	var uv_matches := true
	for part in range(7):
		var expected_uv := PackedVector2Array()
		for surface in cpu._surfaces:
			if surface.part == part: expected_uv.append_array(surface.uvs)
		var arrays: Array = gpu._instances[part].mesh.surface_get_arrays(0)
		uv_matches = uv_matches and arrays[Mesh.ARRAY_TEX_UV] == expected_uv
	check("all packed GPU UVs match original CPU source surfaces", uv_matches)
	var max_error := 0.0
	for clip in [1001, 1004, 1406, 204, 207]:
		check("real source animation clip%d exists" % clip, animator.set_animation(clip, 0, 58 if clip == 207 else 0))
		for t in range(3): animator.tick(2)
		var before: Array[Transform3D] = animator.world_pose.duplicate()
		cpu.update_pose(animator)
		gpu.update_pose(animator)
		check("GPU does not mutate source matrices%d" % clip, animator.world_pose == before)
		var bones: Array = gpu._gpu_materials[0].get_shader_parameter("bones")
		for part in range(7):
			var arrays: Array = gpu._instances[part].mesh.surface_get_arrays(0)
			var expected := PackedVector3Array()
			for s in range(cpu._surfaces.size()):
				if cpu._surfaces[s].part == part: expected.append_array(cpu.vertices[s])
			var c0: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM0]
			var c1: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM1]
			var c2: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM2]
			for v in range(expected.size()):
				var weights: PackedFloat32Array = arrays[Mesh.ARRAY_CUSTOM3]
				var w := Color(weights[v * 4], weights[v * 4 + 1], weights[v * 4 + 2], weights[v * 4 + 3])
				var point: Vector3 = (bones[int(c0[v * 4 + 3])] * arrays[Mesh.ARRAY_VERTEX][v]) * w.r
				point += (bones[int(c1[v * 4 + 3])] * Vector3(c0[v * 4], c0[v * 4 + 1], c0[v * 4 + 2])) * w.g
				point += (bones[int(c2[v * 4 + 3])] * Vector3(c1[v * 4], c1[v * 4 + 1], c1[v * 4 + 2])) * w.b
				point += (bones[int(arrays[Mesh.ARRAY_TEX_UV2][v].x)] * Vector3(c2[v * 4], c2[v * 4 + 1], c2[v * 4 + 2])) * w.a
				max_error = maxf(max_error, point.distance_to(expected[v]))
	check("actual packed mesh and shader uniform weighted positions match CPU", max_error < 0.001)
	metrics.gpu_packed_cpu_max_error_m = max_error
	if DisplayServer.get_name() != "headless":
		animator.set_animation(1001, 0, 0)
		animator.tick(0)
		cpu.update_pose(animator, true)
		gpu.update_pose(animator, true)
		for view in lab.hunter_views: view.visible = false
		lab.boar_view.visible = false
		lab.telegraph.visible = false
		for control in [lab.hud, lab.title, lab.scene_button]: control.visible = false
		lab.add_child(cpu)
		lab.add_child(gpu)
		cpu.position = Vector3(-2.7, 0, 0)
		gpu.position = cpu.position
		var focus := cpu.position + Vector3.UP * 1.0
		lab.camera.position = focus + Vector3(sin(1.15) * cos(0.28), sin(0.28), cos(1.15) * cos(0.28)) * 3.8
		lab.camera.look_at(focus)
		gpu.visible = false
		await _capture("material_samepose_cpu")
		cpu.visible = false
		gpu.visible = true
		await _capture("material_samepose_gpu")
		animator.set_animation(1406, 0, 0)
		for i in range(8): animator.tick(2)
		cpu.update_pose(animator, true)
		gpu.update_pose(animator, true)
		cpu.visible = true
		gpu.visible = false
		await _capture("material_attack_cpu")
		cpu.visible = false
		gpu.visible = true
		await _capture("material_attack_gpu")
		for view in lab.hunter_views: view.visible = true
		lab.boar_view.visible = true
		for control in [lab.hud, lab.title, lab.scene_button]: control.visible = true
		lab._sync_views(false)
		lab._update_camera()
	cpu.free()
	gpu.free()

func _capture(label: String) -> void:
	lab._update_hud()
	await process_frame
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var path := output_directory.path_join(label + ".png")
	root.get_texture().get_image().save_png(path)
	captures.append(ProjectSettings.globalize_path(path))

func _measure(proxy: bool) -> void:
	lab.session.reset()
	lab.possess(0)
	lab.set_reduced(proxy)
	for i in range(120):
		lab.advance_tick()
		lab._update_camera()
		await process_frame
	var frames: Array[float] = []
	var views: Array[float] = []
	var sims: Array[float] = []
	var wall_start := Time.get_ticks_usec()
	for i in range(120):
		var start := Time.get_ticks_usec()
		lab.advance_tick()
		lab._update_camera()
		lab._update_hud()
		views.append(lab.view_us / 1000.0)
		sims.append(lab.sim_us / 1000.0)
		await process_frame
		if DisplayServer.get_name() != "headless": await RenderingServer.frame_post_draw
		frames.append((Time.get_ticks_usec() - start) / 1000.0)
	metrics["proxy" if proxy else "full16"] = {"frames": 120, "warmup_frames": 120, "elapsed_s": (Time.get_ticks_usec() - wall_start) / 1000000.0,
		"frame_ms": _stats(frames), "view_ms": _stats(views), "sim_ms": _stats(sims),
		"draw_calls": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"video_memory_bytes": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED), "static_memory_bytes": Performance.get_monitor(Performance.MEMORY_STATIC)}

func _stats(values: Array[float]) -> Dictionary:
	var sum := 0.0
	for value in values: sum += value
	values.sort()
	return {"mean": sum / values.size(), "p95": values[113]}
