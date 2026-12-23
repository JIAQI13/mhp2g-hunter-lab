extends SceneTree

const Results = preload("res://tests/results_writer.gd")
var lab: Node3D
var checks := 0
var failures: Array[String] = []
var cues := 0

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

func tap(code: int) -> void:
	key(code, true)
	key(code, false)

func ticks(n: int) -> void:
	for i in range(n):
		lab.simulation_tick()
	lab.update_visuals()

func capture(tag: String) -> void:
	if "--capture" not in OS.get_cmdline_user_args():
		return
	await process_frame
	RenderingServer.force_draw(false)
	var directory := Results.directory()
	var path := directory.path_join(tag + ".png")
	check(DirAccess.make_dir_recursive_absolute(directory) == OK
		and root.get_texture().get_image().save_png(path) == OK, "capture: " + tag)

func windup(count: int) -> void:
	lab.reset_lab()
	tap(KEY_Q)
	ticks(100)
	check(lab.controller.is_drawn(), "Q draws the sword")
	key(KEY_J, true)
	for i in range(200):
		ticks(1)
		if lab.controller.state.charge == count:
			return
	check(false, "charge did not reach %d" % count)

func run() -> void:
	lab = load("res://main.tscn").instantiate()
	root.add_child(lab)
	lab.set_physics_process(false)
	lab.set_process(false)
	await process_frame
	check(not lab.hunt_mode and not lab.panel.visible, "launch into unobstructed training")
	check(lab.boar_view.visible and lab.target_label.visible and not lab.monster.ai_enabled, "static monster on launch")
	check(not lab.danger_marker.visible and lab.get_node("Ground") is StaticBody3D, "flat field without diagnostic markers")
	var packs := []
	if lab.hunter_view != null and lab.hunter_view.visible:
		for part in lab.hunter_view.appearance.parts:
			packs.append(int(part.pack_id))
	check(packs == [1920,2027,2282,2636,2971,3288,3408] and not lab.skeleton.visible, "original equipment remains available: %s" % [packs])
	var mercenary := "--avatar=mercenary" in OS.get_cmdline_user_args()
	var expected := ["mercenary"] if mercenary else ["preview", "glb"]
	check(lab.avatar_actual_mode in expected and lab.hunter_view.avatar.visible
		and not lab.hunter_view._instances[0].visible, "launch with one replacement body")
	if not mercenary and "--builtin-avatar" in OS.get_cmdline_user_args():
		var avatar = lab.hunter_view.avatar
		check(lab.avatar_actual_mode == "preview" and not avatar.has_portrait,
			"standalone launch without local body or portrait")
		check(avatar.skeleton.has_node("AnimeOutfit") and avatar.skeleton.has_node("AnimeHead/Face")
			and avatar.skeleton.has_node("AnimeHead/Expression") and avatar.skeleton.has_node("AnimeHead/HoneyLocks"),
			"complete built-in swordsman with the same hair and outfit")
	var mount: Transform3D = lab.hunter_view.display_weapon_mount()
	var playback: Array = lab.animator.tracks.duplicate(true)
	lab.avatar_picker.item_selected.emit(2)
	check(lab.hunter_view.avatar == null and lab.hunter_view._instances[0].visible
		and lab.hunter_view._instances[0].mesh.get_surface_count() > 0, "switch to original body")
	lab.avatar_picker.item_selected.emit(1)
	check(lab.avatar_actual_mode == "preview" and lab.hunter_view.avatar.skeleton.has_node("AnimeOutfit")
		and not lab.hunter_view._instances[0].visible, "switch to native rig")
	lab.avatar_picker.item_selected.emit(3)
	check(lab.avatar_actual_mode == "mercenary" and lab.avatar_picker.selected == 3
		and lab.avatar_picker.get_item_text(3) == "沙漠佣兵" and not lab.hunter_view._instances[0].visible,
		"select bundled mercenary in the training menu")
	if not mercenary:
		lab.avatar_picker.item_selected.emit(0)
	check(lab.hunter_view.display_weapon_mount().is_equal_approx(mount) and lab.animator.tracks == playback,
		"switching avatars leaves playback and sword untouched")
	var meter = lab.get("charge_meter")
	check(meter != null, "charge meter installed")
	if meter != null:
		check(meter.chime.stream != null and meter.chime.stream.get_length() > 0.2, "audible cue stream")
		meter.filled.connect(func(): cues += 1)
		await capture("training")
		var fixed_pose: Array = lab.monster_animator.world_pose.duplicate()
		var fixed_transform: Transform3D = lab.boar_view.transform
		ticks(300)
		check(lab.hunt.ticks == 0 and lab.controller.state.hp == 100, "training never starts AI or an attack")
		if "--capture" in OS.get_cmdline_user_args():
			var initial: float = lab.orbit
			var distance: float = lab.distance
			lab.orbit = -0.88
			lab.distance = 4.25
			lab.update_visuals()
			await capture("outfit")
			tap(KEY_Q)
			ticks(100)
			await capture("drawn")
			lab.orbit = initial
			lab.distance = distance
		windup(79)
		check(meter.visible and meter.level == 2 and cues == 0, "no full signal at 79")
		ticks(1)
		check(meter.visible and meter.level == 3 and meter.caption.text.contains("蓄力已满") and cues == 1, "full at 80 before release")
		if DisplayServer.get_name() != "headless":
			check(meter.chime.playing, "chime plays on the full-charge edge")
		await capture("full")
		for i in range(20):
			lab.update_visuals()
		ticks(3)
		check(cues == 1 and lab.combat.target_hp == 500, "one cue per windup, no early damage")
		key(KEY_J, false)
		ticks(1)
		check(not meter.visible, "hide upon release")
		for i in range(90):
			ticks(1)
			if lab.combat.hits > 0:
				break
		check(lab.combat.last_damage == 143 and lab.combat.target_hp == 357 and lab.damage_labels.size() == 1, "full release hits for 143")
		if mercenary:
			check(lab.avatar_actual_mode == "mercenary" and lab.hunter_view.avatar.visible,
				"mercenary remains active through reset, draw and impact")
		check(lab.target_hp.value == 357 and lab.target_label.text.contains("357 / 500"), "training HP meter follows applied damage")
		await capture("hit")
		check(fixed_transform == lab.boar_view.transform and fixed_pose == lab.monster_animator.world_pose, "no AI, root motion or pose change on hit")
		tap(KEY_R)
		check(lab.combat.target_hp == 500 and lab.damage_labels.is_empty(), "R clears training damage")
		lab.controller.focus_d7 = true
		windup(63)
		check(meter.level == 2 and cues == 1, "focus has not reached full at 63")
		ticks(1)
		check(meter.level == 3 and cues == 2, "focus reaches full at 64")
		tap(KEY_M)
		check(lab.hunt_mode and lab.monster.ai_enabled and not meter.visible, "switch to hunt clears windup")
		key(KEY_J, false)
		ticks(1)
		tap(KEY_M)
		ticks(1)
		check(not lab.hunt_mode and not lab.monster.ai_enabled and lab.boar_view.transform == fixed_transform, "return to stationary practice")
		lab.controller.focus_d7 = false
		windup(80)
		ticks(11)
		check(not meter.visible and cues == 3, "automatic release clears full indicator")
		key(KEY_J, false)
		lab.controller.focus_d8 = true
		windup(95)
		check(meter.level == 2 and cues == 3, "slow charge not full at 95")
		ticks(1)
		check(meter.level == 3 and cues == 4, "slow charge reaches full at 96")
		key(KEY_J, false)
		lab.reset_lab()
		check(not meter.visible, "actor reset clears the meter")
		lab.controller.focus_d8 = false
		lab.set_hunt_mode(true)
		lab.monster.ai_enabled = false
		ticks(1)
		tap(KEY_Q)
		ticks(100)
		check(lab.controller.is_drawn(), "hunt Q draws")
		key(KEY_J, true)
		for i in range(200):
			lab.simulation_tick()
			if meter.level == 3:
				break
		check(meter.visible and meter.level == 3 and cues == 5, "full cue during hunt: %s" % [[meter.visible, meter.level, cues, lab.controller.state.sub, lab.controller.state.charge]])
		check(lab.controller.queue_incoming(5, 15, 0).status == "pending", "interrupt during charge")
		ticks(1)
		check(not meter.visible and lab.controller.is_recovering(), "no stale charge after interruption")
		key(KEY_J, false)
	var written := Results.write("training_results.json", {"checks":checks, "failures":failures})
	lab.free()
	quit(0 if written and failures.is_empty() else 1)
