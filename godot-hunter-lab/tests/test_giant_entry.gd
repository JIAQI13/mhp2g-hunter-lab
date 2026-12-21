extends SceneTree

const GPUView = preload("res://scripts/giant_hunter_view.gd")
var checks: Array[String] = []
var failures: Array[String] = []
var metrics: Dictionary = {}
var captures: Array[String] = []
var output_directory: String

func _initialize() -> void:
	output_directory = preload("res://tests/result_output.gd").path("res://screenshots/giant-entry-20261018/captures").get_base_dir()
	_run.call_deferred()

func check(label: String, ok: bool) -> void:
	checks.append(label)
	if not ok:
		failures.append(label)
		print("ASSERT FAIL: ", label)

func _capture(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_directory))
	await RenderingServer.frame_post_draw
	var path := output_directory.path_join(label + ".png")
	root.get_texture().get_image().save_png(path)
	captures.append(ProjectSettings.globalize_path(path))

func _click(button: Button) -> void:
	var old_scene := current_scene
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = button.get_viewport().get_final_transform() * button.get_global_rect().get_center()
	event.pressed = true
	Input.parse_input_event(event)
	await process_frame
	check("button waits for real mouse release", current_scene == old_scene)
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	await process_frame
	await process_frame
	await process_frame

func _models_visible(lab: Node3D) -> bool:
	return lab.hunter_views.size() == 16 and lab.hunter_views.all(func(view): return view is GPUView and view.is_visible_in_tree() and view._instances.size() == 7) and lab.proxies.all(func(view): return not view.visible) and lab.boar_view.is_visible_in_tree() and lab.boar_view.scale == Vector3.ONE * 4

func _in_camera(lab: Node3D, point: Vector3) -> bool:
	return not lab.camera.is_position_behind(point) and root.get_visible_rect().has_point(lab.camera.unproject_position(point))

func _run() -> void:
	var main_path: String = ProjectSettings.get_setting("application/run/main_scene")
	check("project main setting is giant scene", main_path == "res://giant_boar_lab.tscn")
	check("real SceneTree resolves configured main", change_scene_to_file(main_path) == OK)
	await process_frame
	await process_frame
	var lab: Node3D = current_scene
	check("configured scene script actually giant", lab.scene_file_path == main_path and lab.get_script().resource_path == "res://scripts/giant_boar_lab.gd")
	check("default sixteen full GPU models and fourfold boar no fallback", _models_visible(lab) and not lab.reduced and lab.session.players.size() == 16)
	check("clear giant sixteen fourfold title and actual counts", lab.title.text == "巨型猪实验 ·1玩家 + 15机器人 ·4倍" and lab.hud.text.contains("场上模型 16/16") and lab.hud.text.contains("存活 16/16") and lab.hud.text.contains("FULL16 GPU"))
	check("default original close camera sees controlled hunter", _in_camera(lab, lab.hunter_views[0].position + Vector3.UP) and is_equal_approx(lab.camera_distance, 8.8) and lab.camera.fov == 48)
	check("explicit spectate sees giant and all sixteen spawn positions", lab.possess(-1) and _in_camera(lab, lab.boar_view.position + Vector3.UP * 3) and lab.hunter_views.all(func(view): return _in_camera(lab, view.position + Vector3.UP)))
	await _capture("explicit_spectate_map")
	check("return from spectate restores close player camera", lab.possess(0) and is_equal_approx(lab.camera_distance, 8.8))
	check("giant owns no LLM request node", lab.find_children("*", "HTTPRequest", true, false).is_empty())
	await _capture("configured_startup")
	var started := Time.get_ticks_usec()
	await create_timer(13.5).timeout
	check("unmodified default real process advances pillar/head P1 hunting", lab.session.tick_id >= 366 and lab.session.tick_id <= 440 and lab.session.wall_contacts >= 1 and lab.session.armor_broken and lab.session.breaks == 1)
	check("default balance leaves time for player loop not premature victory", lab.session.status == "hunting" and lab.session.monster.hp > 0 and lab.session.players.any(func(p): return p.attacks > 0) and lab.selected == 0 and lab.session.players[0].attacks == 0)
	metrics.default_loop = {"ticks":lab.session.tick_id, "status":lab.session.status, "boar_hp":lab.session.monster.hp, "max_charge_hits":lab.session.max_charge_hits, "peak_air":lab.session.peak_air, "elapsed_s":(Time.get_ticks_usec() - started) / 1000000.0}
	lab.session.monster.hp = 0 # Explicit terminal fixture; not default balance evidence.
	lab.advance_tick()
	lab._update_camera()
	lab._update_hud()
	check("victory retains every original actor and live HUD", _models_visible(lab) and lab.hud.text.contains("胜利 · 演员保留") and lab.hud.text.contains("场上模型 16/16"))
	check("victory camera keeps local player rather than forcing whole-team spectate", _in_camera(lab, lab.session.players[lab.selected].position + Vector3.UP) and is_equal_approx(lab.camera.position.distance_to(lab.camera_focus()), 8.8) and lab.selected == 0)
	await _capture("configured_victory")
	var weak_giant: WeakRef = weakref(lab)
	await _click(lab.scene_button)
	lab = null
	var single: Node3D = current_scene
	check("real released button enters original single scene", single.scene_file_path == "res://main.tscn" and single.hunt_mode and single.hunter_view.appearance.parts.size() == 7)
	check("single entry explicitly skips local key and auto networking", not single.llm.load_default_key and not single.llm.has_key() and not single.llm.enabled and single.llm.requests == 0 and single.llm.config_status.contains("离线单人") and single.llm._http.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED)
	check("old giant fully freed no duplicate actors", weak_giant.get_ref() == null and root.get_children().filter(func(node): return node is Node3D).size() == 1)
	await _capture("original_single_return_button")
	var weak_single: WeakRef = weakref(single)
	var weak_llm: WeakRef = weakref(single.llm)
	var cancellation := {"observed": false}
	single.llm.tree_exiting.connect(func(): cancellation.observed = single.monster.llm_plan.is_empty() and not single.monster.llm_pending and single.llm._http.get_http_client_status() == HTTPClient.STATUS_DISCONNECTED)
	await _click(single.scene_button)
	single = null
	check("real released single button returns fresh giant", current_scene.scene_file_path == main_path and _models_visible(current_scene) and current_scene.session.tick_id < 10)
	check("LLM cancels before scene exit and old single fully freed", cancellation.observed and weak_single.get_ref() == null and weak_llm.get_ref() == null)
	var memory_before := Performance.get_monitor(Performance.MEMORY_STATIC)
	var orphans_before := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for cycle in range(3):
		await _click(current_scene.scene_button)
		check("repeat offline single has zero relay requests %d" % cycle, not current_scene.llm.load_default_key and current_scene.llm.requests == 0 and not current_scene.llm.has_key())
		await _click(current_scene.scene_button)
		check("repeat giant has sixteen models one scene %d" % cycle, _models_visible(current_scene) and root.get_children().filter(func(node): return node is Node3D).size() == 1)
	metrics.switch_static_growth_bytes = Performance.get_monitor(Performance.MEMORY_STATIC) - memory_before
	metrics.switch_orphan_growth = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) - orphans_before
	check("repeated switches no orphan node growth", metrics.switch_orphan_growth == 0)
	check("repeated switches bounded static memory", metrics.switch_static_growth_bytes < 6000000)
	await _capture("returned_giant")
	for expected in ["res://main.tscn", main_path]:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_F6
		key.keycode = KEY_F6
		key.pressed = true
		Input.parse_input_event(key)
		await process_frame
		key.pressed = false
		Input.parse_input_event(key)
		await process_frame
		await process_frame
		check("real F6 scene switch %s" % expected, current_scene.scene_file_path == expected)
		if expected == "res://main.tscn":
			check("F6 single remains offline with no ambient key load", not current_scene.llm.load_default_key and not current_scene.llm.has_key() and current_scene.llm.requests == 0)
	metrics.renderer = RenderingServer.get_current_rendering_method()
	metrics.device = RenderingServer.get_video_adapter_name()
	var file := FileAccess.open(preload("res://tests/result_output.gd").path("res://tests/giant_entry_results.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"checks": checks, "failures": failures, "metrics": metrics, "screenshots": captures}, "\t"))
	print("GIANT ENTRY ", checks.size(), " checks / ", failures.size(), " failures; ", JSON.stringify(metrics))
	quit(0 if failures.is_empty() else 1)
