extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const DT := 1.0 / 60.0
var lab: Node3D
var failures: Array[String] = []
var checks := 0
var tiers := []
var pixels := {}
var capture := false

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func frame() -> void:
	lab._physics_process(DT)
	lab._process(DT)

func tap(code: int) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.physical_keycode = code
		e.pressed = pressed
		Input.parse_input_event(e)
		Input.flush_buffered_events()

func draw() -> void:
	tap(KEY_Q)
	for i in 65:
		lab.simulation_tick()
	lab._process(DT)
	check(lab.controller.is_drawn(), "keyboard draw")

func check_layout() -> void:
	lab.panel.show()
	for hunting in [false, true]:
		lab.set_hunt_mode(hunting)
		for rhythm in [false, true]:
			lab.rhythm_toggle.button_pressed = rhythm
			lab.update_visuals()
			await process_frame
			var panel: Rect2 = lab.panel.get_global_rect()
			var help: Rect2 = lab.help.get_global_rect()
			var viewport := root.get_visible_rect()
			check(viewport.encloses(panel) and viewport.encloses(help) and help.end.x <= panel.position.x,
				"hunt=%s rhythm=%s panel=%s help=%s view=%s" % [hunting,rhythm,panel,help,viewport])
	lab.panel.hide()
	lab.rhythm_toggle.button_pressed = false
	lab.set_hunt_mode(false)

func compare(tag: String) -> void:
	if not capture:
		return
	await RenderingServer.frame_post_draw
	var on := root.get_texture().get_image()
	lab.aura.hide()
	RenderingServer.force_draw(false)
	var off := root.get_texture().get_image()
	lab.aura.show()
	var n := 0
	for y in range(0, on.get_height(), 2):
		for x in range(0, on.get_width(), 2):
			var d := on.get_pixel(x,y) - off.get_pixel(x,y)
			if maxf(absf(d.r), absf(d.g)) > 0.10:
				n += 1
	pixels[tag] = n
	check(n > 60, "visible aura %s %d" % [tag,n])
	check(on.save_png(Results.directory().path_join(tag + ".png")) == OK, "save " + tag)
	await process_frame

func windup() -> void:
	draw()
	Input.action_press("lab_triangle")
	var before := 0
	var last := 48.0
	for i in 270:
		frame()
		var level: int = lab.charge_meter.level
		if before != level:
			tiers.append({"level":level, "count":lab.controller.state.charge, "fov":lab.camera.fov})
			check(level == before + 1 and lab.impact.flash > 0.1, "pulse %d" % level)
			check(lab.camera.fov < last and lab.camera.v_offset < 0.0, "camera detent %d" % level)
			last = lab.camera.fov
			await compare("tier%d" % level)
			before = level
		if lab.charge_meter.progress == 77 and not pixels.has("inward"):
			await compare("inward")
		if level > 0:
			var grip: Transform3D = lab.soft_sword.body.transform
			var raw: Transform3D = lab.hunter_view.weapon_pose[0]
			check(grip.origin.is_equal_approx(raw.origin * 0.01 + Vector3.UP * lab.hunter_view.lift)
				and grip.basis.is_equal_approx(raw.basis * 0.01), "display grip follows charge")
			if level == 3:
				break
	check(tiers.size() == 3, "three edges")
	Input.action_release("lab_triangle")
	for i in 120:
		frame()
		if lab.combat.hits > 0:
			break
	check(lab.combat.last_damage == 171 and lab.combat.hits == 1 and lab.combat.target_hp == 329, "perfect 171, one contact")
	check(lab.controller.rhythm.bonus_ready and lab.rhythm_hint.visible, "bonus shown on release")
	for i in 90:
		frame()
	check(lab.controller.rhythm.bonus_ready and not lab.rhythm_hint.visible, "prompt fades before reward expires")

func action_paths() -> void:
	lab.reset_lab()
	lab.soft_toggle.button_pressed = false
	lab.impact.camera_motion = false
	draw()
	Input.action_press("lab_triangle")
	for i in 200:
		frame()
		if lab.charge_meter.level == 1:
			break
	check(lab.camera.fov == 48.0 and lab.camera.v_offset == 0.0, "reduced motion during pulse")
	check(lab.hunter_view.grip_error < 0.001 and lab.aura.visible, "original grip and pulse")
	tap(KEY_SPACE)
	for i in 12:
		frame()
	check(lab.controller.rhythm.armored and lab.controller.state.charge == 30, "J + space uses shoulder, not roll")
	tap(KEY_V)
	check(lab.rhythm_toggle.button_pressed and lab.controller.rhythm.armored, "cannot switch rules mid-attack")
	if capture:
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(Results.directory().path_join("shoulder.png")) == OK, "save shoulder")
		await process_frame
	for i in 16:
		frame()
	check(lab.charge_meter.level == 2 and not lab.controller.rhythm.armored, "hold through to next tier")
	Input.action_release("lab_triangle")
	tap(KEY_M)
	frame()
	check(lab.hunt_mode and lab.hunt.offset_enabled and not lab.aura.visible and not lab.rhythm_hint.visible,
		"hunt inherits choice, not feedback")
	check(not lab.controller.rhythm.bonus_ready and not lab.charge_meter.visible, "clear reward and HUD")
	await counter()
	lab.reset_hunt()
	tap(KEY_V)
	check(not lab.controller.rhythm.enabled and not lab.hunt.offset_enabled, "classic selected")

func counter() -> void:
	lab.reset_hunt()
	lab.impact.camera_motion = true
	# Match test_charge_offset._step's four-tick diagonal approach, not the startup camera.
	lab.orbit = 1.15
	var j: int = lab.controller.TRIANGLE
	var up: int = j | lab.controller.CIRCLE
	for t in range(1, 154):
		if t == 88:
			Input.action_press("lab_forward")
		if t == 92:
			Input.action_release("lab_forward")
		var input: Dictionary = lab.input_snapshot()
		input.held = j if t <= 3 else up if t in [29,108] else 0
		lab.tick_hunt(input)
	lab._process(DT)
	check(lab.combat_events.any(func(e):return e.event == "offset"), "natural clash at 153")
	check(lab.impact.remaining == 0.25 and lab.impact.rate < 0.05 and lab.rhythm_hint.visible,
		"clash slows both actors and prompts fresh press")
	var audio = lab.impact.audio
	check(audio.has_method("clash_clip"), "distinct metallic cue")
	if audio.has_method("clash_clip"):
		var metal: AudioStreamWAV = audio.clash_clip()
		check(metal == audio.clash_clip() and metal.data != audio.hit_clip(1.0).data, "cached metal, not the normal hit")
		if capture:
			check(audio._contact.stream == metal, "clash voice selected")
	if capture:
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(Results.directory().path_join("offset.png")) == OK, "save clash")
		await process_frame
	lab.tick_hunt({"held":j})
	check(lab.combat_events.any(func(e):return e.event == "attack_spawn" and e.record == 93 and e.attack_scale == 130),
		"new J ripostes at full power")
	check(lab.monster.state.mode == "hit" and lab.controller.state.hp == 80, "stagger, no second incoming")
	lab._process(DT)
	check(not lab.rhythm_hint.visible, "prompt consumed")
	lab.reset_hunt()
	for t in range(1,77):
		lab.monster.ai_enabled = t >= 37
		lab.tick_hunt({"held":j if t <= 3 else up if t == 33 else 0})
	check(lab.hunt.hunter_hits == 1 and lab.monster.state.hp == 954 and lab.controller.state.hp == 100,
		"simultaneous contact damages monster only")
	check(lab.impact.hits == 0 and lab.impact.remaining == 0.25, "clash replaces ordinary feedback on same step")

func run() -> void:
	lab = load("res://main.tscn").instantiate()
	root.add_child(lab)
	lab.set_process(false)
	lab.set_physics_process(false)
	await process_frame
	if "--capture" in OS.get_cmdline_user_args():
		capture = DisplayServer.get_name() != "headless" and DirAccess.make_dir_recursive_absolute(Results.directory()) == OK
		check(capture, "GPU capture required")
	check(not lab.controller.rhythm.enabled, "baseline rules on launch")
	await check_layout()
	tap(KEY_V)
	check(lab.controller.rhythm.enabled and lab.get("aura") != null, "V enables rhythm")
	if lab.controller.rhythm.enabled and lab.get("aura") != null:
		await windup()
		await action_paths()
	var written := Results.write("charge_lab_results.json", {"checks":checks,"failures":failures,"tiers":tiers,"pixels":pixels})
	lab.free()
	quit(0 if written and failures.is_empty() else 1)
