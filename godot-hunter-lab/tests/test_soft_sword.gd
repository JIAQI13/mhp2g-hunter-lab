extends SceneTree

const Results = preload("res://tests/results_writer.gd")
var lab: Node3D
var checks := 0
var failures: Array[String] = []
var peak := 0.0
var lit := 0
var light_pixels := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func run() -> void:
	lab = load("res://main.tscn").instantiate()
	root.add_child(lab)
	lab.set_physics_process(false)
	lab.set_process(false)
	await process_frame
	var sword = lab.get("soft_sword")
	check(sword != null and sword.is_visible_in_tree(), "procedural sword visible on launch")
	check(not lab.hunter_view._instances[6].visible, "no second sword on the back")
	if sword != null:
		check(sword.body.mesh is ArrayMesh and sword.body.mesh.get_surface_count() >= 2, "built-in mesh, separate grip")
		check(sword.trail is Trail3D and not sword.trail.emitting, "native trail starts clear")
		check(sword.bend == Vector2.ZERO, "rigid on back")
		_sequence(sword)
		_spring(sword)
		if "--capture" in OS.get_cmdline_user_args():
			await _capture(sword)
	var written := Results.write("soft_sword_results.json", {"checks": checks, "failures": failures,
		"peak_bend_rad": peak, "sweep_emitting_ticks": lit, "light_pixels": light_pixels})
	lab.free()
	quit(0 if written and failures.is_empty() else 1)

func _mount(sword) -> void:
	var view = lab.hunter_view
	for z in [-66.0, -12.0, 0.0]:
		var p := Vector3(0.4, 0, z)
		var expected: Vector3 = (view.weapon_pose[0] * p) * 0.01 + Vector3.UP * view.lift
		check((sword.body.transform * p).distance_to(expected) < 0.00001, "mount at %s" % z)
	check(sword.trail.position.distance_to(sword.body.transform * sword.tip_local()) < 0.00001, "trail follows bent tip")
	check(sword.bend.length() < 0.85, "bounded bend")

func _sequence(sword) -> void:
	lab.controller.toggle_weapon()
	for i in range(55):
		lab.simulation_tick()
		_mount(sword)
		check(not sword.trail.emitting, "no draw trail %d" % i)
	lab.snapshots.append({"held":lab.controller.CIRCLE})
	for i in range(96):
		lab.simulation_tick()
		_mount(sword)
		peak = maxf(peak, sword.bend.length())
		if sword.trail.emitting:
			lit += 1
			check(lab.controller.state.primary == 1406, "only the sweep emits")
			var before: Vector2 = sword.bend
			var tip: Vector3 = sword.trail.global_position
			for j in range(3):
				lab.update_visuals()
			check(before == sword.bend and tip == sword.trail.global_position, "render cannot advance spring")
	check(lit >= 2 and lit < 24 and not sword.trail.emitting, "short sweep flash")
	check(peak > 0.2, "visible sweep lag")
	check(lab.combat.last_damage == 36 and lab.combat.hits == 1, "training hit unchanged")
	lab.soft_toggle.button_pressed = false
	check(not sword.visible and lab.hunter_view._instances[6].visible, "restore original")
	lab.soft_toggle.button_pressed = true
	lab.skin_toggle.button_pressed = false
	check(not sword.is_visible_in_tree() and lab.skeleton.visible, "debug view stays separate")
	lab.skin_toggle.button_pressed = true
	lab.preview_action(1, 19)
	var release_lit := false
	for i in range(170):
		lab.simulation_tick()
		if lab.charge_meter.visible:
			check(not sword.trail.emitting, "no trail during charge")
		if sword.trail.emitting:
			release_lit = true
			break
	check(release_lit, "charged swing emits")
	lab.set_hunt_mode(true)
	check(not sword.trail.emitting and sword.trail.get_current_length() == 0 and sword.bend == Vector2.ZERO, "switch clears effects")
	lab.monster.ai_enabled = false
	for i in range(60):
		lab.tick_hunt({"held":lab.controller.TRIANGLE if i == 0 else 0})
	var hunt_lit := false
	for i in range(90):
		lab.tick_hunt({"held":lab.controller.CIRCLE if i == 0 else 0})
		hunt_lit = hunt_lit or sword.trail.emitting
	check(hunt_lit, "hunt also drives the trail")
	lab.reset_training()

func _spring(sword) -> void:
	var mount: Transform3D = sword.body.transform
	sword.step(mount, true, false)
	mount.basis = mount.basis * Basis(Vector3.UP, 0.45)
	sword.step(mount, true, false)
	check(sword.bend.x < -0.02, "tip trails a sudden right turn")
	var rebound := false
	for i in range(50):
		sword.step(mount, true, false)
		rebound = rebound or sword.bend.x > 0.01
	check(rebound and sword.bend.length() < 0.002, "opposite overshoot then rest")
	sword.step(Transform3D(mount.basis, mount.origin + Vector3(9,0,0)), true, true)
	check(sword.bend == Vector2.ZERO and not sword.trail.emitting, "no teleport streak")

# A nonzero Trail3D length alone doesn't prove that a custom material draws.
func _capture(sword) -> void:
	if DisplayServer.get_name() == "headless":
		check(false, "--capture requires a rendering display")
		return
	if DirAccess.make_dir_recursive_absolute(Results.directory()) != OK:
		check(false, "create capture directory")
		return
	lab.reset_lab()
	lab.controller.toggle_weapon()
	for i in range(55):
		lab.simulation_tick()
	lab.snapshots.append({"held":lab.controller.CIRCLE})
	var captured := false
	for i in range(60):
		lab.simulation_tick()
		lab.update_visuals()
		lab.boar_view.hide()
		lab.camera.h_offset = 0.0
		var point: Vector3 = lab.actor.position + Vector3(0, 1.34, 0.66)
		lab.camera.position = point + Vector3(-5.23, 2.24, 2.4)
		lab.camera.look_at(point)
		await RenderingServer.frame_post_draw
		if not captured and sword.trail.get_current_length() > 2.5:
			captured = true
			var on := root.get_texture().get_image()
			sword.trail.layers = 0
			RenderingServer.force_draw(false)
			var off := root.get_texture().get_image()
			sword.trail.layers = 1
			for y in range(0, on.get_height(), 2):
				for x in range(0, on.get_width(), 2):
					if on.get_pixel(x, y).r - off.get_pixel(x, y).r > 0.1:
						light_pixels += 1
			check(on.save_png(Results.directory().path_join("sweep.png")) == OK, "save sweep")
		await process_frame
	check(light_pixels > 100, "trail adds light to rendered pixels: %d" % light_pixels)
	check(sword.trail.get_current_length() == 0, "trail fades after swing")
