extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const DT := 1.0 / 60.0
var lab: Node3D
var fx
var checks := 0
var failures: Array[String] = []
var samples := {}
var capture := false
var pixels := {}

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func _frame(dt := DT) -> void:
	lab._physics_process(dt)
	lab._process(dt)

func _draw() -> void:
	lab.reset_lab()
	lab.controller.toggle_weapon()
	for i in 55:
		lab.simulation_tick()
	lab.update_visuals()
	check(lab.controller.is_drawn(), "draw in training")

func _compare_render(tag: String, glow := false) -> void:
	await RenderingServer.frame_post_draw
	var on := root.get_texture().get_image()
	if glow:
		lab.soft_sword.set_feedback(0, 0, 0)
	else:
		fx.burst.hide()
	RenderingServer.force_draw(false)
	var off := root.get_texture().get_image()
	lab.update_visuals()
	if not glow:
		fx.burst.show()
	var count := 0
	for y in range(0, on.get_height(), 2):
		for x in range(0, on.get_width(), 2):
			var delta := on.get_pixel(x,y) - off.get_pixel(x,y)
			if maxf(absf(delta.g), absf(delta.b)) > 0.10:
				count += 1
	pixels[tag] = count
	check(on.save_png(Results.directory().path_join(tag + ".png")) == OK, "save " + tag)
	check(count > 75, tag + " visible in training camera: " + str(count))
	await process_frame

func _attack(heavy: bool) -> void:
	if heavy:
		Input.action_press("lab_triangle")
		for i in 300:
			_frame()
			if lab.charge_meter.level == 3:
				break
		Input.action_release("lab_triangle")
		check(lab.camera.fov < 45.0 and fx.flash > 0.5, "full charge compresses FOV and flashes")
		check(lab.soft_sword.feedback_charge > 0.9 and lab.soft_sword.feedback_flash > 0.5, "charge reaches blade")
		check(fx.swings == 0 and fx.hits == 0, "windup is not an attack")
		if capture:
			await _compare_render("charged", true)
	else:
		lab.snapshots.append({"held": lab.controller.CIRCLE})
	var lead := -1
	for i in 150:
		_frame()
		if fx.swings and lead == -1:
			lead = i
		if lab.combat.hits:
			check(lead >= 0 and i > lead, "whoosh precedes contact")
			break
	check(lab.combat.hits == 1 and lab.combat.target_hp == (357 if heavy else 464), "unchanged HP")
	check(fx.swings == 1 and fx.hits == 1 and fx.burst.visible, "single strike")
	check(lab.camera.fov > 48.0, "FOV opens on contact")
	if fx.hits == 0:
		return
	var contact_fov: float = lab.camera.fov
	var vertical: float = lab.camera.v_offset
	var contact_tick: int = lab.controller.state.ticks
	var angle_y: float = lab.animator.world_pose[14].basis.z.normalized().y
	# The raised ankle can meet the blade as early as the boar's back.
	if heavy and angle_y <= 0.85:
		check(fx.rate < 0.1, "low contact resists on the contact sample")
	elif heavy:
		var high: float = lab.soft_sword.trail.global_position.y
		check(fx.rate > 1.0, "early vertical contact still cuts in, axis y: " + str(angle_y))
		for i in 2:
			_frame()
			if fx.rate < 1.0:
				break
		check(lab.controller.state.ticks == contact_tick + 1 and lab.soft_sword.trail.global_position.y < high - 0.25,
			"one sample deeper before resistance")
	check(fx.rate < 0.1 and fx.rate > 0 and is_finite(fx.remaining) and Engine.time_scale == 1.0, "local resistance")
	var p: Vector3 = fx.burst.global_position
	var error := INF
	for volume in lab.training_volumes:
		var nearest := Geometry3D.get_closest_point_to_segment(p, volume.a, volume.b)
		error = minf(error, absf(p.distance_to(nearest) - volume.radius))
	check(error < 0.001, "spark on target capsule")
	var before: int = lab.controller.state.ticks
	var camera: Transform3D = lab.camera.transform
	var grip: Transform3D = lab.soft_sword.body.transform
	var tip: Vector3 = lab.soft_sword.trail.position
	var duration: float = fx.remaining
	var first_fov: float = lab.camera.fov
	samples["full" if heavy else "sweep"] = {"remaining_ms": duration * 1000, "fov": contact_fov,
		"kick_y": vertical, "strength": fx.strength, "damage": lab.combat.last_damage, "contact": p,
		"axis_y": angle_y, "entry_steps": before - contact_tick}
	if capture:
		await _compare_render("full" if heavy else "sweep")
	for i in 6:
		lab.update_visuals()
	check(lab.camera.transform.is_equal_approx(camera) and lab.camera.fov == first_fov, "redraw is idempotent")
	fx.camera_motion = false
	lab.update_visuals()
	check(lab.camera.fov == 48 and lab.camera.v_offset == 0 and lab.camera.h_offset == -0.25 and fx.burst.visible,
		"reduced motion leaves the hit readable")
	fx.camera_motion = true
	lab.snapshots.append({"held": lab.controller.CROSS})
	lab.snapshots.append({"held": 0})
	_frame()
	check(lab.camera.fov < first_fov and lab.camera.transform != camera, "camera still moves during resistance")
	check(lab.soft_sword.body.transform == grip, "no grip jitter")
	var diff: float = tip.distance_to(lab.soft_sword.trail.position)
	check(diff > 0.0001 and diff <= 0.04, "moving tip, bounded amplitude: %f" % diff)
	check(lab.soft_sword.trail.position.is_equal_approx(grip * lab.soft_sword.tip_local()), "trail tracks tip")
	_frame()
	check(lab.controller.state.ticks == before and lab.snapshots.size() == 2, "no tick or lost edges in contact")
	var released := false
	var push := false
	for i in 45:
		_frame()
		push = push or fx.rate > 1.0
		if lab.controller.state.ticks == before + 1:
			released = lab.controller.state.held == lab.controller.CROSS
	check(push and released and lab.snapshots.is_empty(), "follow-through and buffered press")
	check(lab.controller.state.ticks - before < 23, "lost time is not replayed")
	check(fx.hits == 1 and fx.swings == 1 and lab.combat.hits == 1, "no feedback or damage replay")
	check(fx.rate == 1 and not fx.burst.visible and lab.soft_sword.feedback_tremor == 0, "effects settle")
	check(lab.camera.fov == 48 and lab.camera.v_offset == 0 and lab.camera.h_offset == -0.25, "camera settles")

func _split_frame(parts: int) -> Dictionary:
	_draw()
	lab.snapshots.append({"held": lab.controller.CIRCLE})
	for i in 150:
		_frame()
		if fx.swings:
			break
	var start: int = lab.controller.state.ticks
	lab.snapshots.append({"held": 0})
	for i in parts:
		_frame(0.14 / parts)
	check(fx.hits == 1 and lab.combat.target_hp == 464 and fx.rate < 0.1, "contact inside frame: %d parts" % parts)
	return {"ticks":lab.controller.state.ticks - start, "remainder":lab.accumulator, "slow":fx.remaining}

func _other_paths() -> void:
	var single := _split_frame(1)
	var sliced := _split_frame(14)
	check(single.ticks == sliced.ticks and is_equal_approx(single.remainder, sliced.remainder)
		and is_equal_approx(single.slow, sliced.slow), "long frame does not step through resistance")
	_draw()
	fx.strike({"record":4, "applied_damage":2}, Vector3.UP)
	check(fx.rate == 1 and fx.hits == 0 and not fx.burst.visible, "kick is not a sword impact")
	fx.strike({"record":93, "applied_damage":1, "damage":143, "position":Vector3.ZERO}, Vector3.DOWN, 0.35)
	check(fx.strength == 1.0 and fx.rate < 0.1, "late lethal downstroke resists immediately at full power")
	_draw()
	lab.controller.state.position.x = 550
	lab.snapshots.append({"held": lab.controller.CIRCLE})
	for i in 150:
		_frame()
	check(fx.swings == 1 and not fx.hits and not lab.combat.hits and not fx.burst.visible, "whiff only whooshes")
	_draw()
	lab.soft_toggle.button_pressed = false
	lab.snapshots.append({"held": lab.controller.CIRCLE})
	for i in 120:
		_frame()
		if fx.hits:
			break
	check(fx.swings == 1 and fx.hits == 1 and fx.rate < 0.1, "original sword shares hit path")
	lab.reset_target()
	lab.update_visuals()
	check(fx.rate == 1.0 and not fx.burst.visible and lab.camera.fov == 48.0, "R clears hit")
	lab.soft_toggle.button_pressed = true
	lab.reset_hunt()
	lab.monster.ai_enabled = false
	lab.controller.state.position = Vector3.ZERO
	lab.monster.state.position = Vector3(0,0,-180)
	lab.simulation_tick()
	lab.snapshots.append({"held": lab.controller.TRIANGLE})
	for i in 100:
		lab.simulation_tick()
	lab.snapshots.append({"held": lab.controller.CIRCLE})
	for i in 150:
		_frame()
		if fx.hits:
			break
	check(lab.monster.state.hp == 964 and fx.hits == 1 and fx.burst.visible, "hunt hit")
	var tick: int = lab.hunt.ticks
	_frame(0.045)
	check(lab.hunt.ticks == tick and lab.controller.state.ticks == tick and lab.monster.state.ticks == tick,
		"both actors on same local clock")
	lab.reset_training()
	check(fx.hits == 0 and fx.swings == 0 and fx.rate == 1 and not fx.burst.visible, "mode clears effects")

func run() -> void:
	lab = load("res://main.tscn").instantiate()
	root.add_child(lab)
	lab.set_physics_process(false)
	lab.set_process(false)
	await process_frame
	if "--capture" in OS.get_cmdline_user_args():
		capture = DisplayServer.get_name() != "headless" and DirAccess.make_dir_recursive_absolute(Results.directory()) == OK
		check(capture, "GPU and output directory required")
	fx = lab.get("impact")
	check(fx != null, "impact feedback installed")
	if fx != null:
		_draw()
		await _attack(false)
		_draw()
		await _attack(true)
		if samples.size() == 2:
			check(samples.full.remaining_ms > samples.sweep.remaining_ms * 1.7, "stronger hit resists longer")
			check(samples.full.fov > samples.sweep.fov and samples.full.kick_y < -0.05, "heavy downward kick")
		_other_paths()
	var written := Results.write("impact_feedback_results.json", {"checks":checks,"failures":failures,"samples":samples,"pixels":pixels})
	lab.free()
	quit(0 if written and failures.is_empty() else 1)
