extends Node3D

const Session = preload("res://scripts/giant_hunt_session.gd")
var session := Session.new()
var hunter_animators: Array[HunterAnimator] = []
var hunter_views: Array[HunterView] = []
var proxies: Array[MeshInstance3D] = []
var markers: Array[MeshInstance3D] = []
var clips: Array[int] = []
var boar_animator := HunterAnimator.new()
var boar_view := BulldromeView.new()
var boar_clip := -1
var camera := Camera3D.new()
var hud := Label.new()
var roster := Label.new()
var player_label := Label3D.new()
var accumulator := 0.0
var selected := 0
var input_edges: Array[int] = []
var last_held := 0
var dragging := false
const PLAYER_ORBIT := 1.15
const PLAYER_ELEVATION := 0.28
const PLAYER_DISTANCE := 8.8
const MIN_DISTANCE := 3.8
const MAX_DISTANCE := 70.0
var camera_elevation := PLAYER_ELEVATION
var reduced := false
var debug_visible := false
var camera_angle := PLAYER_ORBIT
var camera_distance := PLAYER_DISTANCE
var player_camera := Vector3(PLAYER_ORBIT, PLAYER_ELEVATION, PLAYER_DISTANCE)
var stage_view := StageView.new()
var help := Label.new()
var telegraph := MeshInstance3D.new()
var sim_us := 0
var view_us := 0
var frame_ms := 0.0
var view_steps := 0
var boar_view_steps := 0
var title := Label.new()
var scene_button := Button.new()
var test_frames := -1
var rendered := 0
var capture_directory := ""
var pillar := MeshInstance3D.new()
var mud_armor := MeshInstance3D.new()
var special_view := SandboxSpecialView.new()
var mechanic_captures: Dictionary = {}
var frame_samples: Array[float] = []
var mud_fragments: Array[MeshInstance3D] = []
var weakpoint := MeshInstance3D.new()

func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--test-frames="):
			test_frames = int(arg.split("=")[1])
		elif arg.begins_with("--capture-path="):
			capture_directory = arg.trim_prefix("--capture-path=")
	HunterInput.configure()
	_build_ui()
	var source := HunterAnimator.new()
	if not source.load_data() or not session.configure(source.data.combat, 16, 1045, source.data, PLAYER_ORBIT) :
		_startup_failed("源动作/战斗数据加载失败")
		return
	boar_animator = session.boss_animator
	add_child(boar_view)
	if not boar_view.configure(boar_animator):
		_startup_failed("巨型猪模型加载失败")
		return
	boar_view.scale = Vector3.ONE * Session.GIANT_SCALE
	var appearance = JSON.parse_string(FileAccess.get_file_as_string("res://assets/hunter_appearance.json"))
	if not HunterView._valid_data(appearance):
		_startup_failed("猎人原模型数据加载失败")
		return
	for i in range(16):
		var animator := HunterAnimator.new()
		animator.use_shared_data(source.data)
		animator.set_animation(1001, 0, 0)
		hunter_animators.append(animator)
		clips.append(1001)
		var view: HunterView = HunterView.new() if OS.get_cmdline_user_args().has("--cpu-view") else preload("res://scripts/giant_hunter_view.gd").new()
		add_child(view)
		if not view.configure_shared(animator, appearance):
			_startup_failed("猎人 %02d 完整模型绑定失败（未切代理）" % (i + 1))
			return
		hunter_views.append(view)
		var proxy := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.35
		capsule.height = 1.8
		proxy.mesh = capsule
		proxy.material_override = _material(Color.from_hsv(float(i) / 16, 0.65, 0.95))
		proxy.visible = false
		add_child(proxy)
		proxies.append(proxy)
		var marker := MeshInstance3D.new()
		var disc := CylinderMesh.new()
		disc.top_radius = 0.6
		disc.bottom_radius = 0.6
		disc.height = 0.025
		marker.mesh = disc
		marker.material_override = proxy.material_override
		add_child(marker)
		markers.append(marker)
	session.local_lift = hunter_views[0].lift
	_build_stage()
	_sync_views(false)
	_update_hud()
	if OS.get_cmdline_user_args().has("--verify-player"):
		add_child(preload("res://tests/test_giant_player.gd").new())

func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	canvas.add_child(title)
	title.position = Vector2(20, 10)
	title.text = "巨型猪实验 ·1玩家 + 15机器人 ·4倍"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color("ffda75"))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(hud)
	hud.position = Vector2(20, 44)
	hud.add_theme_font_size_override("font_size", 14)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(roster)
	roster.position = Vector2(20, 315)
	roster.add_theme_font_size_override("font_size", 16)
	roster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	roster.visible = false
	canvas.add_child(help)
	help.position = Vector2(20, 570)
	help.add_theme_font_size_override("font_size", 13)
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	help.visible = false
	help.text = "WASD/左摇杆移动 · J/Y按住蓄力松开斩 · K/B横斩 · J+K上捞 · U/X收刀 · Q拔/收 · F踢\nShift/R肩键防御(拔刀)/冲刺(收刀) · Space/A回避/危险跑飞扑 · 右键拖/右摇杆镜头\n滚轮/方向上下 3.8–70m缩放 · R重开并复位镜头 · P暂停 · Tab接管 · B观战/返回 · V代理诊断\nH诊断信息/标记 · Esc帮助 · F6切换离线单人 · stage008静态布局XZ扩展4.5倍/保留原高度，仅平地碰撞\nP1：固定岩柱引撞 → 5秒头部窗口削泥铠 → 永久弱点与两段冲锋；身体伤害不破铠\n飞天旋转锁圈砸地 / 后方臭气 / 激光 / 有限牙弹自动轮换，均为既有原创沙盒技能，非原作/联网"
	canvas.add_child(scene_button)
	scene_button.position = Vector2(1040, 18)
	scene_button.size = Vector2(220, 44)
	scene_button.text = "返回原单人实验（离线）"
	scene_button.pressed.connect(change_lab_scene)
	for label in [hud, roster, help]:
		label.add_theme_color_override("font_outline_color", Color("182a36"))
		label.add_theme_constant_override("outline_size", 4)

func _startup_failed(reason: String) -> void:
	push_error(reason)
	hud.text = "启动失败：%s\n没有回退到单人或代理模型。" % reason
	set_process(false)
	if test_frames >= 0:
		get_tree().quit(1)

func change_lab_scene() -> void:
	session.paused = true
	get_tree().set_meta("lab_offline_entry", true)
	var error := get_tree().change_scene_to_file("res://main.tscn")
	if error != OK:
		get_tree().remove_meta("lab_offline_entry")
		session.paused = false
		push_error("无法返回单人实验：%s" % error)

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	return material

func _build_stage() -> void:
	stage_view.name = "OriginalStage008"
	add_child(stage_view)
	if not stage_view.configure({}, true, Session.LIMIT):
		_startup_failed("stage008原纹理/扩展平地配置失败")
		return
	var stone := CylinderMesh.new()
	stone.top_radius = Session.PILLAR_RADIUS
	stone.bottom_radius = Session.PILLAR_RADIUS
	stone.height = Session.OBSTACLE_HEIGHT
	stone.radial_segments = 16
	pillar.mesh = stone
	var stone_material := _material(Color("968774"))
	stone_material.albedo_texture = load("res://assets/stage008_texture0.png")
	pillar.material_override = stone_material
	pillar.position = session.obstacle_position + Vector3.UP * 1.1
	add_child(pillar)
	var patch := SurfaceTool.new()
	patch.begin(Mesh.PRIMITIVE_TRIANGLES)
	for point in session.mud_patch:
		patch.add_vertex(point)
	patch.generate_normals()
	mud_armor.mesh = patch.commit()
	var mud_material := _material(Color("6b452c"))
	mud_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mud_armor.material_override = mud_material
	add_child(mud_armor)
	var chip := SphereMesh.new()
	chip.radius = 0.16
	chip.height = 0.25
	chip.radial_segments = 5
	chip.rings = 3
	for i in range(8):
		var fragment := MeshInstance3D.new()
		fragment.mesh = chip
		fragment.material_override = mud_armor.material_override
		fragment.visible = false
		add_child(fragment)
		mud_fragments.append(fragment)
	var outline := TorusMesh.new()
	outline.inner_radius = 0.58
	outline.outer_radius = 0.65
	weakpoint.mesh = outline
	var glow := _material(Color("ffbd64"))
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	weakpoint.material_override = glow
	weakpoint.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(weakpoint)
	add_child(special_view)
	special_view.configure(session.special)
	var warning := PlaneMesh.new()
	warning.size = Vector2((Session.BODY_RADIUS + Session.HUNTER_RADIUS) * 2, Session.CHARGE_SPEED * Session.CHARGE_TICKS * Session.DT + (Session.BODY_HALF_LENGTH + Session.BODY_RADIUS + Session.HUNTER_RADIUS) * 2)
	telegraph.mesh = warning
	var warning_material := _material(Color(1, 0.5, 0.12, 0.22))
	warning_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	warning_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	telegraph.material_override = warning_material
	telegraph.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(telegraph)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -35, 0)
	light.light_energy = 1.5
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 100
	add_child(light)
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("152335")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c8dfff")
	env.ambient_light_energy = 0.7
	environment.environment = env
	add_child(environment)
	add_child(player_label)
	player_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	player_label.no_depth_test = false
	player_label.font_size = 20
	player_label.pixel_size = 0.004
	player_label.modulate = Color("ffda75")
	add_child(camera)
	camera.current = true
	camera.fov = 48
	camera.near = 0.1
	camera.far = 250
	camera.h_offset = 0.3
	_update_camera()

func camera_focus() -> Vector3:
	if selected < 0 or session.players.is_empty():
		return Vector3.ZERO
	var player: Vector3 = session.players[selected].position
	return player + Vector3.UP * 1.6 + (boar_view.position - player).limit_length(6) * 0.35

func reset_camera() -> void:
	camera_angle = PLAYER_ORBIT if selected >= 0 else 0.38
	camera_elevation = PLAYER_ELEVATION if selected >= 0 else 0.6
	camera_distance = PLAYER_DISTANCE if selected >= 0 else 34.0
	player_camera = Vector3(PLAYER_ORBIT, PLAYER_ELEVATION, PLAYER_DISTANCE)
	dragging = false
	_update_camera()

func _update_camera() -> void:
	var focus := camera_focus()
	camera.position = focus + Vector3(sin(camera_angle) * cos(camera_elevation), sin(camera_elevation), cos(camera_angle) * cos(camera_elevation)) * camera_distance
	camera.look_at(focus)

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_R:
			session.reset()
			input_edges.clear()
			last_held = 0
			boar_clip = -1
			for i in range(clips.size()):
				clips[i] = -1
			accumulator = 0
			_sync_views(false)
			reset_camera()
		KEY_F6:
			change_lab_scene()
			return
		KEY_H:
			debug_visible = not debug_visible
			roster.visible = debug_visible
			_sync_views(false)
		KEY_ESCAPE:
			help.visible = not help.visible
		KEY_P:
			session.paused = not session.paused
		KEY_TAB:
			for offset in range(1, 17):
				if possess(posmod(selected + offset, 16)):
					break
		KEY_B:
			possess(-1 if selected >= 0 else 0)
		KEY_V:
			set_reduced(not reduced)
		KEY_LEFT:
			camera_angle -= 0.2
		KEY_RIGHT:
			camera_angle += 0.2
		KEY_UP:
			camera_distance = maxf(MIN_DISTANCE, camera_distance - 0.4)
		KEY_DOWN:
			camera_distance = minf(MAX_DISTANCE, camera_distance + 0.4)
	_update_camera()

func possess(identity: int) -> bool:
	if not session.set_controlled(identity):
		return false
	if selected >= 0 and identity < 0:
		player_camera = Vector3(camera_angle, camera_elevation, camera_distance)
		camera_angle = 0.38
		camera_elevation = 0.6
		camera_distance = 34.0
	elif selected < 0 and identity >= 0:
		camera_angle = player_camera.x
		camera_elevation = player_camera.y
		camera_distance = player_camera.z
	selected = session.controlled
	input_edges.clear()
	last_held = 0
	_update_camera()
	return true

func input_snapshot() -> Dictionary:
	if selected < 0 or session.local_controller == null:
		return {"held":0,"mag":0,"direction":0,"bits":0}
	return HunterInput.snapshot(int(session.local_controller.state.yaw), camera_angle)

func _input(event: InputEvent) -> void:
	if not is_node_ready() or selected < 0 or session.local_controller == null:
		return
	if event is InputEventKey and event.echo:
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventJoypadMotion:
		var snapshot := input_snapshot()
		if snapshot.held != last_held:
			input_edges.append(int(snapshot.held))
		last_held = snapshot.held
		if event.is_action_pressed("lab_weapon") and not session.local_controller.is_recovering():
			input_edges.append(HunterController.SQUARE if session.local_controller.is_drawn() else HunterController.TRIANGLE)
			input_edges.append(int(snapshot.held))

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			dragging = event.pressed
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera_distance = maxf(MIN_DISTANCE, camera_distance - 0.4)
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera_distance = minf(MAX_DISTANCE, camera_distance + 0.4)
	if event is InputEventMouseMotion and dragging:
		camera_angle -= event.relative.x * 0.006
		camera_elevation = clampf(camera_elevation + event.relative.y * 0.004, 0.05, 0.9)

func set_reduced(value: bool) -> void:
	reduced = value
	for i in range(16):
		hunter_views[i].visible = not reduced
		proxies[i].visible = reduced
	_sync_views(false)

func _process(delta: float) -> void:
	frame_ms = delta * 1000.0
	if not session.paused:
		accumulator += minf(delta, 0.2)
		# Bound catch-up, never multiply monster owners. Display stalls slow real time.
		var steps := 0
		while accumulator >= Session.DT and steps < 4:
			advance_tick()
			accumulator -= Session.DT
			steps += 1
	var look := Input.get_vector("lab_look_left", "lab_look_right", "lab_look_up", "lab_look_down", 0.18)
	camera_angle -= look.x * delta * 2.0
	camera_elevation = clampf(camera_elevation + look.y * delta, 0.05, 0.9)
	_update_camera()
	_update_hud()
	rendered += 1
	if test_frames >= 0:
		if rendered > 120 and capture_directory.is_empty():
			frame_samples.append(frame_ms)
		_capture_mechanic()
		if rendered == 3:
			_capture_frame("default_startup")
		if rendered >= test_frames:
			set_process(false)
			await _capture_frame("default_final")
			print("DEFAULT GIANT ", JSON.stringify({"scene": scene_file_path, "configured_main": ProjectSettings.get_setting("application/run/main_scene"), "actors": hunter_views.size(), "scale": str(boar_view.scale), "reduced": reduced, "ticks": session.tick_id, "status": session.status, "max_charge_hits": session.max_charge_hits, "peak_air": session.peak_air, "rendered_frames": rendered, "wall_contacts":session.wall_contacts, "armor_hp":session.armor_hp, "breaks":session.breaks, "specials_seen":session.specials_seen, "frame_cost":frame_statistics()}))
			get_tree().quit()

func frame_statistics() -> Dictionary:
	if frame_samples.is_empty():
		return {"measured":false, "note":"capture runs excluded"}
	frame_samples.sort()
	var total := 0.0
	for cost in frame_samples:
		total += cost
	return {"measured":true, "warmup_frames":120, "samples":frame_samples.size(), "mean_ms":total/frame_samples.size(), "p50_ms":frame_samples[frame_samples.size()/2], "p95_ms":frame_samples[int(frame_samples.size()*.95)], "note":"no PNG; no before/after claim"}

func _capture_mechanic() -> void:
	if capture_directory.is_empty():
		return
	var label := ""
	if session.monster.phase == "wall_stagger" and session.monster.remaining < 110:
		label = "wall_stagger_mud"
	elif session.monster.phase == "break_recovery":
		label = "head_broken"
	elif session.monster.phase == "brake":
		label = "two_leg_brake"
	elif session.monster.phase == "second_charge":
		label = "second_charge"
	elif session.special.kind == "slam" and session.special.stage in ["ascent", "locked"]:
		label = "slam_air_" + session.special.stage
	elif session.special.kind == "tusk" and session.special.projectile.get("active", false) and session.special.projectile.distance >= 2:
		label = "tusk_flight"
	elif session.special.stage == "active":
		label = session.special.kind + "_active"
	if not label.is_empty() and not mechanic_captures.has(label):
		mechanic_captures[label] = session.tick_id
		_capture_frame(label)

func _capture_frame(label: String) -> void:
	if capture_directory.is_empty() or DisplayServer.get_name() == "headless":
		return
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(capture_directory)) != OK:
		push_error("截图目录不可写")
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_directory.path_join(label + ".png"))

func advance_tick(inputs: Dictionary = {}) -> void:
	if session.paused:
		return
	if selected >= 0 and inputs.is_empty():
		var raw := input_snapshot()
		if not input_edges.is_empty():
			raw.held = input_edges.pop_front()
		# Block edges owned by the launch/recovery, not a deferred attack on landing.
		if session.players[selected].mode in ["air", "recover"] or session.local_controller.is_dead():
			input_edges.clear()
		raw.generation = session.players[selected].generation
		inputs[selected] = raw
	var start := Time.get_ticks_usec()
	session.tick(inputs)
	sim_us = Time.get_ticks_usec() - start
	_sync_views(true)

func _sync_views(advance: bool) -> void:
	var start := Time.get_ticks_usec()
	boar_clip = session.boss_clip
	if advance:
		boar_view_steps += 1
	boar_view.position = session.monster.position
	boar_view.rotation.y = atan2(session.monster.direction.x, session.monster.direction.z)
	boar_view.update_pose(boar_animator)
	boar_view.set_hit_flash(session.flash_ticks > 6)
	mud_armor.visible = not session.armor_broken
	mud_armor.transform = session.mud_transform()
	weakpoint.visible = session.armor_broken and session.status == "hunting"
	weakpoint.transform = session.head_transform()
	weakpoint.scale = Vector3.ONE * (1.0 + sin(session.tick_id * 0.15) * 0.08)
	for i in range(mud_fragments.size()):
		var fragment := mud_fragments[i]
		fragment.visible = not session.break_effect.is_empty()
		if fragment.visible:
			var age: float = (30.0 - session.break_effect.remaining) * Session.DT
			var velocity := Vector3(sin(i * TAU / 8) * 2.5, 3.0 + (i % 3) * 0.5, cos(i * TAU / 8) * 2.5)
			fragment.position = session.break_effect.origin + velocity * age - Vector3.UP * 4.0 * age * age
			fragment.rotation = Vector3(i, age * 4.0, age * 3.0)
	pillar.position = session.obstacle_position + Vector3.UP * Session.OBSTACLE_HEIGHT * 0.5
	special_view.sync(session.special)
	telegraph.visible = session.monster.phase in ["windup", "second_windup", "brake"] and session.status == "hunting"
	var warning_direction: Vector3 = session.monster.locked_direction if session.monster.phase == "brake" else session.monster.direction
	telegraph.position = session.monster.position + warning_direction * (Session.CHARGE_SPEED * Session.CHARGE_TICKS * Session.DT * 0.5 + Session.BODY_FORWARD_OFFSET) + Vector3.UP * 0.055
	telegraph.rotation.y = atan2(warning_direction.x, warning_direction.z)
	for i in range(16):
		var p: Dictionary = session.players[i]
		var clip := 1001
		match p.action:
			"run": clip = 1004
			"attack": clip = 1406
			"dodge": clip = 28
			"launched": clip = 204
			"landing": clip = 207
			"dead": clip = 210
		var animator: HunterAnimator = hunter_animators[i]
		if i == session.controlled:
			animator = session.local_animator
		else:
			if clips[i] != clip:
				animator.set_animation(clip, 4, 58 if clip == 207 else 0)
				clips[i] = clip
			if advance:
				animator.tick(2.0)
		if advance:
			view_steps += 1
		var view: HunterView = hunter_views[i]
		view.position = p.position
		view.rotation.y = p.yaw
		if not reduced:
			view.update_pose(animator, session.local_controller.is_drawn() if i == session.controlled else true)
		proxies[i].position = p.position + Vector3.UP * 0.9
		markers[i].visible = debug_visible
		markers[i].position = Vector3(p.position.x, 0.04, p.position.z)
		markers[i].scale = Vector3.ONE * (1.3 if selected == i else 1.0)
	player_label.visible = debug_visible and selected >= 0
	if selected >= 0:
		player_label.position = session.players[selected].position + Vector3.UP * 2.4
		player_label.text = "PLAYER %02d" % (selected + 1)
	view_us = Time.get_ticks_usec() - start

func _update_hud() -> void:
	var flying := 0
	var living := 0
	var text := ""
	for p in session.players:
		if p.mode == "air": flying += 1
		if p.hp > 0: living += 1
		text += "%02d  %3d HP %-7s%s" % [p.identity + 1, p.hp, p.mode, "  <" if selected == p.identity else ""]
		text += "\n" if p.identity % 2 == 1 else "   "
	roster.text = text
	var renderer := RenderingServer.get_current_rendering_method()
	title.text = "巨型猪实验 ·1玩家 + 15机器人 ·4倍" if selected >= 0 else "巨型猪实验 ·16机器人 ·显式观战 ·4倍"
	var round_text := ("玩家 + 机器人狩猎中" if selected >= 0 else "机器人观战中") if session.status == "hunting" else ("胜利 · 演员保留，R重开" if session.status == "victory" else "战败 · 演员保留，R重开")
	hud.text = "%s | 场上模型 %d/16 · 存活 %d/16 · 本地机器人（无网络）\n" % [round_text, hunter_views.size(), living]
	hud.text += "Boar %d / %d HP | %s | AIR %d (peak %d) | charge hits %d / max %d\n" % [session.monster.hp, session.monster.max_hp, session.monster.phase, flying, session.peak_air, session.last_charge_hits, session.max_charge_hits]
	hud.text += "30Hz tick %d | sim %.2fms | view %.2fms | frame %.2fms | %s / %s | batch peak %d\n" % [session.tick_id, sim_us / 1000.0, view_us / 1000.0, frame_ms, renderer, "PROXY" if reduced else ("FULL16 CPU" if OS.get_cmdline_user_args().has("--cpu-view") else "FULL16 GPU"), session.peak_batch]
	if selected >= 0:
		var s: Dictionary = session.local_controller.state
		hud.text += "PLAYER %02d HP %d/%d | stamina %d/%d | charge %d LEVEL %d | %s | hit %d\n" % [selected + 1, s.hp, s.hp_max, s.stamina, s.stamina_max, s.charge, session.local_controller.charge_level(s.charge), session.local_controller.observable_action(), session.last_player_damage]
	else:
		hud.text += "EXPLICIT SPECTATE · Tab接管存活地面猎人\n"
	hud.text += "WASD/左摇杆移动 | J/Y按住蓄力松开斩 | K/B横斩 | J+K上捞 | U/X收刀 | Q拔/收 | F踢\n"
	hud.text += "Shift/R肩键防御(拔刀)/冲刺(收刀) | Space/A回避/危险跑飞扑 | 右键拖/右摇杆镜头\n"
	hud.text += "R重开 | P暂停 | 方向键镜头 | V full/proxy | Tab切换(地面) | B显式观战\n"
	hud.text += "原HunterController大剑loop；90m巨型胶囊/顶飞/24000HP是MOD适配，非原猪/网络规则。\n"
	hud.text += "%s | %s" % [RenderingServer.get_video_adapter_name(), RenderingServer.get_current_rendering_driver_name()]
	if not debug_visible:
		var view_mode := "PROXY" if reduced else ("FULL16 CPU" if OS.get_cmdline_user_args().has("--cpu-view") else "FULL16 GPU")
		hud.text = "%s · 场上模型 %d/16 · 存活 %d/16 · %s\nBoar %d/%d HP · %s · 镜头 %.1fm · stage008平地±45m适配\n" % [round_text, hunter_views.size(), living, view_mode, session.monster.hp, session.monster.max_hp, session.monster.phase, camera_distance]
		if selected >= 0:
			var state: Dictionary = session.local_controller.state
			hud.text += "PLAYER %02d HP %d/%d · 耐力 %d · 蓄力等级%d · %s\n" % [selected + 1, state.hp, state.hp_max, state.stamina, session.local_controller.charge_level(state.charge), session.local_controller.observable_action()]
		hud.text += "WASD移动 · J蓄力 · 右键环绕 · 滚轮/↑↓缩放 · B观战 · R重开 · Esc帮助 · H诊断"
	var skill: String = "%s / %s" % [session.special.kind, session.special.stage] if not session.special.kind.is_empty() else session.monster.phase
	hud.text += "\n头部泥铠 %d/%d · %s · 最近 %s ×%.2f / 玩家刀伤%d\n" % [session.armor_hp, Session.ARMOR_HP, "已破：永久弱点 / 前摇18tick / 两冲" if session.armor_broken else "头伤削铠，撞岩倒地5秒最佳", session.last_region, session.last_multiplier, session.last_player_damage]
	hud.text += "锁定猎人%02d → 站岩后引撞，锁向后横移，绕岩侧打头 · %s" % [session.monster.get("target_identity", -1) + 1, skill]
