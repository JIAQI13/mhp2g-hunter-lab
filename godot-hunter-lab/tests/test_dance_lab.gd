extends SceneTree

const Results = preload("res://tests/results_writer.gd")
var checks := 0
var failures: Array[String] = []
var lab: Node3D

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok and failures.size() < 20:
		failures.append(message)

func tap(code: int) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()

func button(code: JoyButton) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()

func exercise_show(rigged: bool) -> void:
	check(lab.dance_program == "show" and lab.hud.text.contains("三式连战"), "open show")
	check(lab.hud.get_theme_constant("outline_size") >= 3 and lab.target_label.get_theme_constant("outline_size") >= 3, "contrast over moving legs")
	check(lab.hud.position.y + lab.hud.get_combined_minimum_size().y <= lab.hunter_hp.position.y
		and lab.hunter_hp.position.y + lab.hunter_hp.size.y < lab.target_label.position.y, "hunter meter below HP, above boss")
	lab.controller.state.position = Vector3(0, 0, -800)
	var contacts := []
	for t in 540:
		lab.simulation_tick()
		var p: Dictionary = lab.dance_pose
		check(p.tick == t and lab.dance_state == "running", "uninterrupted show %d" % t)
		check(lab.training_volumes.size() == (36 if rigged else 10), "hurt zones %d" % t)
		if p.stage == "active" and p.progress == 0:
			contacts.append(t)
			lab.update_visuals()
			check(lab.hud.text.contains(p.cue), "dodge cue %d" % t)
			var count: int = {"moon":5, "side":4, "spin":3}[p.move]
			check(lab.hud.text.contains("%d / %d 拍" % [p.beat, count]), "phrase counter %d" % t)
			var expected: Array = lab.foot_target.volumes() if rigged else lab.dance_view.hurt_volumes()
			check(lab.training_volumes == expected, "strike vs pose %d" % t)
		if t % 180 == 150:
			lab.update_visuals()
			check(lab.hud.text.contains("反击"), "punish cue %d" % t)
	check(contacts == [19,43,67,91,128,192,228,264,300,388,436,488], "all attacks %s" % [contacts])
	check(lab.controller.state.hp == 100, "distant player stays safe")
	tap(KEY_BRACKETRIGHT)
	check(lab.dance_program == "moon" and lab.dance_tick == 0 and lab.controller.state.position == Vector3.ZERO, "restart in moon practice")
	for t in 20:
		lab.simulation_tick()
	check(lab.combat_events.any(func(e): return e.event == "incoming_contact"), "first lane queues")
	button(JOY_BUTTON_DPAD_RIGHT)
	lab.simulation_tick()
	check(lab.dance_program == "side" and lab.dance_pose.move == "side" and lab.controller.state.hp == 100, "practice clears pending damage")
	tap(KEY_R)
	check(lab.dance_program == "side" and lab.dance_tick == 0, "R preserves practice")
	tap(KEY_ESCAPE)
	tap(KEY_BRACKETRIGHT)
	check(lab.panel.visible and lab.dance_program == "side", "menu keeps its own shortcuts")
	tap(KEY_ESCAPE)
	for mode in ["spin", "basic", "show"]:
		tap(KEY_BRACKETRIGHT)
		check(lab.dance_program == mode, "choose " + mode)
	button(JOY_BUTTON_DPAD_LEFT)
	lab.update_visuals()
	check(lab.dance_program == "basic", "wrap to original three steps")

func exercise() -> void:
	var rigged: bool = lab.foot_target != null and lab.foot_target.rig != null
	var original: String = lab.combat.target_identity
	check(not lab.dance_mode and not lab.dance_view.visible, "opt-in only")
	tap(KEY_B)
	lab.update_visuals()
	check(lab.dance_mode and not lab.hunt_mode and lab.dance_state == "running", "B opens dance duel")
	check(lab.dance_view.visible and not lab.boar_view._instance.visible, "never draw boar over dancer")
	if rigged:
		check(lab.foot_target.is_visible_in_tree() and not lab.dance_view.has_node("Dancer"), "only original legs")
		for side in ["l", "r"]:
			var pearls: Node3D = lab.foot_target.rig.get_node_or_null("Anklet_" + side + "/Pearls")
			check(pearls != null and pearls.is_visible_in_tree(), "original pearls " + side)
	else:
		check(lab.dance_view.has_node("Dancer") and not lab.dance_view.has_node("Dancer/LeftShoe"), "barefoot fallback")
		for side in ["Left", "Right"]:
			var pearls: Node3D = lab.dance_view.get_node_or_null("Dancer/" + side + "/Shin/Pearls")
			check(pearls != null and pearls.is_visible_in_tree(), "fallback pearls " + side)
	check("dance_program" in lab, "missing show and single-phrase selector")
	if not "dance_program" in lab:
		return
	exercise_show(rigged)
	check(lab.hunter_hp.visible and lab.target_label.visible and lab.hud.text.contains("后交叉"), "duel HUD")
	check(lab.combat.target_identity == "dance_boss" and not lab.training_volumes.is_empty(), "real hurt geometry")
	check(not lab._moving_target() and lab.danger_toggle.disabled, "no training fixtures")
	tap(KEY_C)
	check(lab.distance > 12, "overview camera")
	tap(KEY_C)
	var contacts := []
	for i in 600:
		# Stay outside the mirrored strike after knockback, then step back
		# onto the marked spot every half-cycle to test lethal queued hits.
		if i == 207:
			check(contacts == [2] and lab.controller.state.hp == 72, "knockback exits the next strike")
		if i in [300, 420, 540]:
			lab.controller.state.position = Vector3.ZERO
		lab.simulation_tick()
		if i % 9 == 0:
			lab.update_visuals()
			var expected: Array = lab.foot_target.volumes() if rigged else lab.dance_view.hurt_volumes()
			check(expected == lab.training_volumes and not expected.is_empty(), "stale hurt geometry at %d" % i)
		for event in lab.combat_events:
			if event.event == "incoming_contact":
				check(not contacts.has(event.step_id), "duplicate step")
				contacts.append(event.step_id)
		if lab.dance_state != "running":
			break
	lab.update_visuals()
	check(contacts == [2, 8, 11, 14], "re-entering the same mark is punished on later cycles")
	check(lab.dance_state == "defeat" and lab.controller.state.hp == 0 and lab.round_panel.visible, "defeat")
	var frozen: Dictionary = lab.simulation_tick()
	check(frozen.events.is_empty() and lab.combat_events.is_empty(), "no repeated events after defeat")
	tap(KEY_R)
	check(lab.dance_state == "running" and lab.controller.state.hp == 100 and lab.dance_pose.step_id == 0, "fresh round")
	for i in 77:
		lab.simulation_tick()
	check(lab.combat_events.any(func(e): return e.event == "incoming_contact") and lab.controller.state.hp == 100, "queued on third landing")
	tap(KEY_R)
	lab.simulation_tick()
	check(lab.controller.state.hp == 100 and lab.combat_events.is_empty(), "restarting clears pending contact")
	tap(KEY_Q)
	lab.combat.target_hp = 1
	for i in 115:
		if i == 30:
			tap(KEY_K)
		if i == 33:
			check(lab.controller.state.cate == 1, "sweep started from actual input")
			tap(KEY_Q)
			check(lab.controller.state.cate == 1, "cannot cancel sweep with training shortcut")
		lab.simulation_tick()
		if lab.dance_state != "running":
			break
	check(lab.combat.hits == 1 and lab.dance_state == "victory", "live sweep can finish the duel")
	var end: Dictionary = lab.dance_pose.duplicate()
	for i in 130:
		lab.simulation_tick()
	lab.update_visuals()
	check(lab.combat.target_hp == 0 and not lab.combat.target_alive, "no training respawn")
	check(lab.dance_pose == end and end.stage == "end" and lab.round_panel.visible, "round lock")
	tap(KEY_R)
	tap(KEY_M)
	check(lab.hunt_mode and not lab.dance_mode and not lab.dance_view.visible, "M enters ordinary hunt")
	button(JOY_BUTTON_RIGHT_STICK)
	check(lab.dance_mode and not lab.hunt_mode and lab.dance_program == "show", "R3 enters fresh show from hunt")
	button(JOY_BUTTON_RIGHT_STICK)
	check(not lab.hunt_mode and not lab.dance_mode and lab.combat.target_identity == original, "return to training")
	check(lab.controller.state.hp == 100 and lab.combat.target_hp == 500, "reset both health pools")
	tap(KEY_B)
	check(lab.preview_action(0,0) and not lab.dance_mode and not lab.dance_view.visible, "preview exits duel")

func run() -> void:
	for fallback in [true, false]:
		lab = load("res://main.tscn").instantiate()
		if fallback:
			lab.foot_glb_path = "res://missing-dance-model.glb"
		root.add_child(lab)
		lab.set_physics_process(false)
		lab.set_process(false)
		check("dance_mode" in lab, "main scene missing dance mode")
		if "dance_mode" in lab:
			exercise()
		lab.free()
	var ok := Results.write("dance_lab_results.json", {"checks": checks, "failures": failures})
	quit(0 if ok and failures.is_empty() else 1)
