extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const DT := 1.0 / 60.0
var lab: Node3D
var failures: Array[String] = []
var checks := 0
var tiers := []
var capture := false
var pulses := []
var hits := []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func frame() -> void:
	lab._physics_process(DT)
	lab._process(DT)

func button(keyboard: bool, first: bool, down: bool) -> void:
	if keyboard:
		var key := InputEventKey.new()
		key.physical_keycode = KEY_J if first else KEY_K
		key.pressed = down
		Input.parse_input_event(key)
	else:
		var pad := InputEventJoypadButton.new()
		pad.button_index = JOY_BUTTON_Y if first else JOY_BUTTON_B
		pad.pressed = down
		Input.parse_input_event(pad)
	Input.flush_buffered_events()

func image(tag: String) -> void:
	if capture:
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(Results.directory().path_join(tag + ".png")) == OK, tag)
		await process_frame

func exercise(soft: bool, tier: int) -> void:
	lab.reset_lab()
	lab.soft_toggle.button_pressed = soft
	lab.impact.camera_motion = soft
	lab.controller.toggle_weapon()
	for i in 75:
		lab.simulation_tick()
	check(lab.controller.is_drawn(), "drawn")
	pulses.clear()
	button(soft,true,true)
	button(soft,false,true)
	var last_fov := 48.0
	var level := 0
	var fx = lab.get("upswing_fx")
	for i in 200:
		frame()
		if not lab.controller.upswing.holding:
			continue
		check(lab.combat.hits == 0 and lab.impact.swings == 0, "no windup contact")
		if capture:
			await process_frame
		if lab.charge_meter.level == level:
			continue
		level = lab.charge_meter.level
		check(lab.charge_meter.visible and lab.charge_meter.caption.text.contains("上撩"), "charge HUD")
		check(lab.aura.visible and lab.impact.flash > 0.0 and lab.hunter_view._upswing_level == level, "flash with grip")
		if fx != null:
			check(fx.visible and fx._sparks.emitting and fx._motes.emitting, "both emitters")
			check(is_equal_approx(fx._chime.pitch_scale,1.0+(level-1)*0.15), "3D pitch")
			check(is_equal_approx(fx._sparks.global_position.y,0.04), "ground sparks")
		if soft:
			check(lab.camera.fov < last_fov and lab.camera.v_offset < 0, "camera step")
			check(lab.soft_sword._rubber.get_shader_parameter("upswing_tint") == lab.controller.upswing.rules.tint(level),
				"soft blade matches tier instead of generic gold")
			last_fov = lab.camera.fov
		else:
			check(lab.camera.fov == 48 and lab.camera.v_offset == 0, "reduced camera motion")
		tiers.append([soft,level,lab.controller.upswing.ticks,lab.camera.fov])
		await image(("soft" if soft else "steel") + str(level))
		if level == tier:
			break
	check(pulses == range(1,tier+1) and level == tier and fx != null, "one cue per tier " + str(pulses))
	button(soft,false,false)
	for i in 3:
		frame()
		if lab.controller.upswing.released:
			break
	button(soft,true,false)
	check(lab.controller.upswing.released and not lab.charge_meter.visible, "single button release")
	if fx != null:
		check(not fx.visible and lab.hunter_view._upswing_level == -1, "stop visual charge")
	if soft:
		check(lab.camera.fov > 48.0 and lab.camera.v_offset > 0.0, "release kick")
	else:
		check(lab.camera.fov == 48 and lab.camera.v_offset == 0, "release without motion")
	for i in 45:
		frame()
		if lab.combat.hits:
			break
	check(lab.combat.last_damage == [46,66,92,128][tier] and lab.combat.hits == 1, "one scaled hit")
	check(lab.impact.hits == 1 and lab.impact.swings == 1 and lab.impact.rate < 0.1 and Engine.time_scale == 1.0, "local resistance")
	hits.append([tier,lab.combat.last_damage,lab.impact.remaining])
	await image("contact" + str(tier))
	for i in 70:
		frame()
	check(lab.camera.fov == 48 and lab.camera.v_offset == 0 and lab.impact.rate == 1.0, "camera and clock restored")

func counter() -> void:
	lab.reset_lab()
	lab.rhythm_toggle.button_pressed = true
	lab.set_hunt_mode(true)
	var j: int = lab.controller.TRIANGLE
	var both: int = j | lab.controller.CIRCLE
	var released := false
	for t in range(1,120):
		lab.monster.ai_enabled = t >= 80
		released = released or lab.controller.upswing.level == 3
		lab.tick_hunt({"held":j if t <= 3 else both if t >= 33 and not released else 0})
		if lab.controller.upswing.holding:
			check(lab.hunt.hunter_attack_events.snapshot().attacks.is_empty(), "no pending clash on hold")
	check(lab.combat_events.any(func(e):return e.event == "offset"), "charged clash")
	check(lab.hunt.hunter_hits == 1 and lab.monster.state.hp == 872 and lab.controller.state.hp == 100,
		"charged clash damages only the monster")
	check(lab.impact.hits == 0 and lab.impact.remaining == 0.25, "clash wins over normal feedback")
	lab.tick_hunt({"held":j})
	check(lab.combat_events.any(func(e):return e.event == "attack_spawn" and e.record == 93 and not e.has("upswing_power")), "unmodified counter")

func run() -> void:
	lab = load("res://main.tscn").instantiate()
	root.add_child(lab)
	lab.set_process(false)
	lab.set_physics_process(false)
	await process_frame
	if "--capture" in OS.get_cmdline_user_args():
		capture = DisplayServer.get_name() != "headless" and DirAccess.make_dir_recursive_absolute(Results.directory()) == OK
		check(capture, "GPU capture required")
	lab.charge_meter.tier_up.connect(func(n): pulses.append(n))
	await exercise(true,3)
	await exercise(false,1)
	check(hits[0][2] > hits[1][2] and hits[0][2] > 0.2, "increasing resistance")
	counter()
	var written := Results.write("upswing_lab_results.json",{"checks":checks,"failures":failures,"tiers":tiers,"hits":hits})
	lab.free()
	quit(0 if written and failures.is_empty() else 1)
