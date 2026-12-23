extends SceneTree

const View = preload("res://scripts/hunter_view.gd")
const SoftSword = preload("res://scripts/soft_sword.gd")
const Results = preload("res://tests/results_writer.gd")
const STATE := {"position": Vector3.ZERO, "yaw": 0, "flags410": 8}
var rules := preload("res://scripts/upswing_tuning.gd").new()
var animator := HunterAnimator.new()
var view := View.new()
var sword := SoftSword.new()
var checks := 0
var failures: Array[String] = []
var pixels := {}

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures.append(label)
	return ok

func _run() -> void:
	root.add_child(view)
	view.add_child(sword)
	if _check(animator.load_data() and view.configure(animator), "configure") and _check(
			animator.set_animation(1407, 0, 66) and not animator.tick(0).is_empty(), "hold frame"):
		_pose()
		_light()
		if DisplayServer.get_name() != "headless" and failures.is_empty():
			await _render()
	view.free()
	var written := Results.write("upswing_glow_results.json", {
		"checks": checks, "failures": failures, "pixels": pixels})
	quit(0 if written and failures.is_empty() else 1)

func _pose() -> void:
	view.sync(STATE, animator)
	var raw := view.display_weapon_mount()
	var world := animator.world_pose.duplicate()
	var quarter := 0.25 / rules.breath_hz
	view.set_upswing(true, 0, rules.warm, quarter, rules)
	view.advance_charge(quarter, 0)
	view.sync(STATE, animator)
	var offset := Vector3.UP * rules.breath_cm
	var pose := view._charge.display(world)
	for bone in [5, 8, 10, 14, 18, 20]:
		var expected := Vector3.ZERO if bone in [5, 8] else offset
		_check((pose[bone].origin - world[bone].origin).distance_to(expected) < 0.0001,
			"zero-tier breath bone %d" % bone)
	_check(view.display_weapon_mount().origin.distance_to(raw.origin + offset * 0.01) < 0.00001
		and view.grip_error < 0.00001, "original follows palm")
	_check(animator.world_pose == world and view.sample_weapon_mount(STATE, animator) == raw,
		"no breath in simulation")
	view.charge_tier(1, animator)
	view.advance_charge(0.0, 1)
	view.set_upswing(true, 1, rules.warm, 0.0, rules)
	view.sync(STATE, animator, false)
	sword.body.transform = view.display_weapon_mount()
	_check(sword.body.transform.origin.distance_to(raw.origin + offset * 0.01) < 0.00001,
		"tier lock preserves phase and soft grip")
	view.advance_charge(0.0, 0)
	view.set_upswing(false, 0, Color.TRANSPARENT, 0.0, null)
	view.sync(STATE, animator)
	_check(view.display_weapon_mount() == raw and view._charge.display(world) == world, "release")
	var custom := rules.duplicate()
	custom.drop_per_tier = 2.0
	custom.shrug_scale = 0.0
	custom.tremor_hz = 5.0
	custom.tremor_cm = 0.4
	custom.breath_cm = 0
	view.set_upswing(true, 3, rules.red, 0.0, custom)
	view.charge_tier(3, animator)
	view.advance_charge(0.04, 3)
	_check(view._charge.display(world)[14] == world[14], "shrug can be disabled")
	view.advance_charge(0.13, 3)
	pose = view._charge.display(world)
	_check((pose[14].origin - world[14].origin).distance_to(Vector3(0.4,-6,0)) < 0.0001
		and pose[5] == world[5] and pose[8] == world[8], "custom drop and tremor, feet planted")
	view.clear_charge()

func _matches(color: Color, energy: float) -> bool:
	var bases: Array[Material] = []
	bases.append_array(view._materials)
	for i in sword.body.mesh.get_surface_count():
		bases.append(sword.body.mesh.surface_get_material(i))
	for base in bases:
		var glow := base.next_pass as ShaderMaterial
		if energy == 0.0:
			if glow != null:
				return false
		elif glow == null or glow.get_shader_parameter(&"glow_color") != color or not is_equal_approx(
				glow.get_shader_parameter(&"glow_energy"), energy):
			return false
	return true

func _light() -> void:
	_check(_matches(Color.BLACK, 0.0), "no idle passes")
	view.set_upswing(true, 0, rules.warm, 0.0, rules)
	if not _check(_matches(rules.warm, rules.glow_energy), "zero tier steady on all surfaces"):
		return
	var armor := view._materials[0]
	var glow := armor.next_pass as ShaderMaterial
	var gel := sword._rubber.next_pass as ShaderMaterial
	_check(glow.get_shader_parameter(&"cutout") == armor.albedo_texture, "cutout texture")
	view.charge_tier(1, animator)
	view.set_upswing(true, 1, rules.warm, 0.016, rules)
	_check(_matches(rules.warm, rules.glow_flash), "instant tier flash")
	view.set_upswing(true, 1, rules.warm, rules.flash_seconds * 0.5, rules)
	var middle: float = glow.get_shader_parameter(&"glow_energy")
	view.set_upswing(true, 1, rules.orange, 0.0, rules)
	_check(middle > rules.glow_energy and middle < rules.glow_flash and _matches(rules.orange, middle),
		"same tier retints without restarting")
	view.set_hit_flash(true)
	view.set_upswing(true, 1, rules.orange, rules.flash_seconds, rules)
	_check(_matches(Color.BLACK, 0.0) and armor.emission == Color("ff7850"), "hit wins")
	view.set_hit_flash(false)
	_check(_matches(rules.orange, rules.glow_energy) and not armor.emission_enabled,
		"resume aged glow without ordinary tier tint")
	var mount := view.display_weapon_mount()
	sword.step(mount, true, false)
	mount.basis *= Basis(Vector3.UP, 0.8)
	sword.step(mount, true, false)
	sword.set_feedback(0.6, 0.2, -0.75)
	var bend := sword.bend
	view.set_upswing(true, 2, rules.orange, 0.0, rules)
	_check(_matches(rules.orange, rules.glow_flash), "next tier restarts")
	view.set_upswing(true, 3, rules.red, 0.0, rules)
	_check(_matches(rules.red, rules.glow_flash) and armor.next_pass == glow and sword._rubber.next_pass == gel,
		"interrupt flash, reuse passes")
	_check(bend.length() > 0.1 and sword.bend == bend and gel.shader.code.contains(SoftSword.GEL_VERTEX)
		and gel.get_shader_parameter(&"flex") == bend and gel.get_shader_parameter(&"tip_offset_cm") == sword.tip_offset_cm
		and sword.trail.position.is_equal_approx(mount * sword.tip_local()), "gel and glow deform together")
	view.set_upswing(true, 1, rules.warm, 0.0, rules)
	_check(_matches(rules.warm, rules.glow_energy), "decrease cancels flash")
	var late := SoftSword.new()
	view.add_child(late)
	_check(late._rubber.next_pass != null, "late sword sees steady glow")
	late.free()
	view.set_upswing(true, 2, rules.orange, 0.0, rules)
	view.clear_charge()
	view.clear_charge()
	_check(_matches(Color.BLACK, 0.0) and sword.bend == bend and sword.feedback_charge == 0.6, "clear only upswing")
	view.set_upswing(true, 0, rules.warm, 0.0, rules)
	_check(_matches(rules.warm, rules.glow_energy) and gel.get_shader_parameter(&"flex") == bend, "reuse clean")

func _render() -> void:
	root.transparent_bg = true
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.fov = 45
	for target in ["hunter", "original", "gel"]:
		for i in view._instances.size():
			view._instances[i].visible = target == ("original" if i == 6 else "hunter")
		sword.visible = target == "gel"
		if target == "hunter":
			camera.position = Vector3(2, 2, 3)
			camera.look_at(Vector3.UP)
		else:
			var mount := sword.body.transform if sword.visible else view.display_weapon_mount()
			var center := mount * Vector3(0, 0, 80)
			camera.position = center + mount.basis.y.normalized() * 5.5
			camera.look_at(center, mount.basis.z.normalized())
		view.set_upswing(true, 0, rules.warm, 0.0, rules)
		await RenderingServer.frame_post_draw
		var on := root.get_texture().get_image()
		view.set_upswing(false, 0, Color.TRANSPARENT, 0.0, null)
		RenderingServer.force_draw(false)
		var off := root.get_texture().get_image()
		var lit := 0
		var outside := 0
		for y in range(0, on.get_height(), 2):
			for x in range(0, on.get_width(), 2):
				var before := off.get_pixel(x, y)
				if on.get_pixel(x, y).r - before.r > 0.08:
					lit += 1
					if before.a < 0.1:
						outside += 1
		pixels[target] = {"lit": lit, "outside": outside}
		_check(lit > 50 and outside < lit * 0.01, target + " visible, no floating glow")
		await process_frame
	camera.free()
