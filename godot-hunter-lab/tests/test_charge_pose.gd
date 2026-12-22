extends SceneTree

const Animator = preload("res://scripts/hunter_animator.gd")
const Aura = preload("res://scripts/charge_aura.gd")
const View = preload("res://scripts/hunter_view.gd")
const SoftSword = preload("res://scripts/soft_sword.gd")
const Results = preload("res://tests/results_writer.gd")
const STATE := {"position": Vector3(123, 0, -45), "yaw": 8192, "flags410": 8}

var animator := Animator.new()
var view := View.new()
var raw := View.new()
var sword := SoftSword.new()
var checks := 0
var failures: Array[String] = []
var samples: Array[Dictionary] = []
var shoulder_cm := Vector3.ZERO
var points := {}

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures.append(label)
	return ok

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.add_child(view)
	view.add_child(sword)
	if _check(animator.load_data(), "load") and _check(view.configure(animator) and raw.configure(animator), "configure"):
		for method in ["charge_tier", "advance_charge", "clear_charge", "display_weapon_mount", "set_shoulder"]:
			_check(view.has_method(method), "missing " + method)
		_index_vertices()
		_lock_and_mounts()
		_tiers()
		_reset()
		_shoulder()
		_emission()
	raw.free()
	view.free()
	var written := Results.write("charge_pose_results.json", {
		"checks": checks, "failures": failures, "samples": samples,
		"shoulder_cm": [shoulder_cm.x, shoulder_cm.y, shoulder_cm.z]})
	quit(0 if written and failures.is_empty() else 1)

func _pose(frame: int, clip := 1401) -> void:
	_check(animator.set_animation(clip, 0, frame) and not animator.tick(0).is_empty(),
		"pose %d:%d" % [clip, frame])
	raw.sync(STATE, animator)

func _advance(delta: float, level: int) -> void:
	view.advance_charge(delta, level)
	view.sync(STATE, animator)

# Compare actual skinned points against the same frame without feedback.
func _index_vertices() -> void:
	for bone in [2, 5, 8, 12, 14, 16, 18, 20]:
		points[bone] = []
	for i in range(view._surfaces.size()):
		var surface: Dictionary = view._surfaces[i]
		if surface.part == 6:
			continue
		for j in range(surface.vertices.size()):
			var weights: Array = surface.vertices[j]
			if weights.size() != 1 or not points.has(weights[0].bone):
				continue
			if weights[0].bone in [14, 18]:
				var x := absf(weights[0].local_bind.x)
				if x <= 4.0 or x >= 14.0:
					continue
			points[weights[0].bone].append(Vector2i(i, j))
	for bone in points:
		_check(not points[bone].is_empty(), "skinned points for bone %d" % bone)

func _center_cm(source: HunterView, bone: int) -> Vector3:
	var center := Vector3.ZERO
	for p in points[bone]:
		center += source.vertices[p.x][p.y] * 100.0
	return center / maxi(1, points[bone].size())

func _offset_cm(bone: int) -> Vector3:
	return _center_cm(view, bone) - _center_cm(raw, bone)

func _contacts(label: String) -> void:
	for bone in [5, 8]:
		var stable := true
		for p in points[bone]:
			stable = stable and view.vertices[p.x][p.y] == raw.vertices[p.x][p.y]
		_check(stable, label + " planted foot %d" % bone)
	var main := _center_cm(view, 14)
	var support := _center_cm(view, 18)
	var mount := view.weapon_pose[0]
	_check(main.distance_to(mount * view._rear_grip) < 0.001 and view.grip_error < 0.00001,
		label + " rear wrap")
	_check((support - main).slide(mount.basis.z.normalized()).length() < 1.0, label + " front wrap")
	var motion := mount * raw.weapon_pose[0].affine_inverse()
	_check(support.distance_to(motion * _center_cm(raw, 18)) < 0.001, label + " hands move together")
	var error := 0.0
	for i in range(view._surfaces.size()):
		if view._surfaces[i].part == 6:
			for j in range(view.vertices[i].size()):
				var expected := (motion * (raw.vertices[i][j] * 100.0)) * 0.01
				error = maxf(error, view.vertices[i][j].distance_to(expected))
	_check(error < 0.00001, label + " original blade follows hands")

func _lock_and_mounts() -> void:
	_pose(56)
	view.charge_tier(1, animator)
	var captured := raw.weapon_pose[0]
	_check(animator.set_animation(1401, 0, 84) and not animator.tick(0).is_empty(), "move live pose")
	var world := animator.world_pose.duplicate()
	var local := animator.pose.duplicate()
	var tracks := animator.tracks.duplicate(true)
	_advance(0.040, 1)
	_check(view.weapon_pose[0].basis.is_equal_approx(captured.basis), "40ms frozen blade orientation")
	_check(_offset_cm(12).y > 1.0 and _offset_cm(16).y > 1.0, "40ms shrug during lock")
	_contacts("locked")
	var blade := view.weapon_pose.duplicate()
	var skin := view.vertices.duplicate()
	var simulation := view.sample_weapon_mount(STATE, animator)
	_check(simulation == raw.sample_weapon_mount(STATE, animator), "simulation uses current unmodified grip")
	_check(not view.weapon_pose[0].basis.is_equal_approx(captured.basis), "distinct live pose")
	sword.step(simulation, view.weapon_in_hand, false)
	view.sync(STATE, animator, false)
	_check(view.vertices == skin and view.weapon_pose == blade, "repaint after simulation is idempotent")
	_check(not view._instances[6].visible and view.weapon_in_hand, "soft sword hides original")
	sword.body.transform = view.display_weapon_mount()
	sword.set_feedback(0.5, 0.0, 0.25)
	for z in [-66.0, -12.0, 0.0]:
		var grip := Vector3(0.4, 0, z)
		var expected: Vector3 = (blade[0] * grip) * 0.01 + Vector3.UP * view.lift
		_check((sword.body.transform * grip).distance_to(expected) < 0.00001, "soft grip local %s" % z)
	_check(sword.trail.position.is_equal_approx(sword.body.transform * sword.tip_local()), "soft trail")
	_advance(0.019, 1)
	_check(view.weapon_pose[0].basis.is_equal_approx(captured.basis), "59ms still locked")
	raw.sync(STATE, animator)
	_advance(0.001, 1)
	_check(view.weapon_pose[0].basis.is_equal_approx(raw.weapon_pose[0].basis), "60ms live base")
	_contacts("unlocked")
	_check(animator.world_pose == world and animator.pose == local and animator.tracks == tracks,
		"no changes to animator matrices or tracks")

func _tiers() -> void:
	_advance(0.0, 0)
	_pose(64)
	var previous_drop := 0.0
	var previous_shake := 0.0
	for level in [1, 2, 3]:
		var label := "tier %d" % level
		view.charge_tier(level, animator)
		_advance(0.040, level)
		var peak := _offset_cm(12).y
		_advance(0.040, level)
		var settling := _offset_cm(12).y
		_advance(0.040, level)
		var rest := _offset_cm(12).y
		var drop := -_offset_cm(2).y
		_check(peak > 1.0 - previous_drop and peak > settling and settling > rest, label + " rise and sink")
		_check(drop > previous_drop + 0.5 and drop < 8.0, label + " stepped pelvis")
		_check(absf(rest + drop) < 0.001 and absf(_offset_cm(20).y + drop) < 0.001,
			label + " shoulders settle with body at 120ms")
		var start := _offset_cm(14)
		var shake := 0.0
		for step in range(6):
			_advance(1.0 / 60.0, level)
			shake = maxf(shake, start.distance_to(_offset_cm(14)))
		_check(shake < 0.001 if level == 1 else shake > previous_shake + 0.02 and shake < 1.0,
			label + " bounded hand tremor")
		_check(absf(_offset_cm(2).y + drop) < 0.001, label + " stable pelvis")
		_contacts(label)
		samples.append({"level": level, "peak_cm": peak, "drop_cm": drop, "tremor_cm": shake})
		previous_drop = drop
		previous_shake = shake

func _reset() -> void:
	for original in [true, false]:
		_pose(64)
		view.charge_tier(3, animator)
		_advance(0.025, 3)
		_pose(12, 1428)
		view.advance_charge(0.0, 0)
		view.sync(STATE, animator, original)
		_check(view.vertices == raw.vertices and view.weapon_pose == raw.weapon_pose,
			"release during lock, original=%s" % original)
		if not original:
			_check(view.display_weapon_mount() == raw.sample_weapon_mount(STATE, animator),
				"soft sword back to live grip on release")
	_pose(64)
	view.charge_tier(3, animator)
	_advance(0.0, 0)
	_check(view.vertices == raw.vertices, "release in the same frame as tier event")
	_pose(56)
	view.charge_tier(2, animator)
	_advance(0.030, 2)
	view.set_shoulder(0.5)
	view.clear_charge()
	view.sync(STATE, animator)
	_check(view.vertices == raw.vertices and view.weapon_pose == raw.weapon_pose, "clear during lock")

func _shoulder() -> void:
	_pose(64)
	var world := animator.world_pose.duplicate()
	view.set_shoulder(0.5)
	_advance(0.016, 0)
	var half := (_offset_cm(12) + _offset_cm(16)) * 0.5
	view.set_shoulder(1.0)
	_advance(0.016, 0)
	shoulder_cm = (_offset_cm(12) + _offset_cm(16)) * 0.5
	_check(shoulder_cm.z > 10.0 and shoulder_cm.y < -4.0 and shoulder_cm.z > _offset_cm(2).z + 6.0,
		"lean forward and down")
	_check(half.z > 0.0 and half.z < shoulder_cm.z and half.y < 0.0 and half.y > shoulder_cm.y,
		"shoulder follows weight")
	_check(not view.weapon_pose[0].basis.is_equal_approx(raw.weapon_pose[0].basis), "shoulder tilts sword")
	_contacts("shoulder")
	sword.body.transform = view.display_weapon_mount()
	_check((sword.body.transform * view._rear_grip).distance_to(
		_center_cm(view, 14) * 0.01 + Vector3.UP * view.lift) < 0.00001, "soft sword follows shoulder")
	_check(view.sample_weapon_mount(STATE, animator) == raw.sample_weapon_mount(STATE, animator)
		and animator.world_pose == world, "shoulder only affects display")
	view.set_shoulder(0.0)
	view.sync(STATE, animator)
	_check(view.vertices == raw.vertices and view.weapon_pose == raw.weapon_pose, "zero shoulder restores pose")

func _lit(color: Color, energy: float) -> bool:
	for material in view._materials:
		if material.emission_enabled != (energy > 0.0):
			return false
		if energy > 0.0 and (not material.emission.is_equal_approx(color)
				or not is_equal_approx(material.emission_energy_multiplier, energy)):
			return false
	return true

func _emission() -> void:
	_pose(64)
	var body := view._meshes[3].surface_get_material(0) as StandardMaterial3D
	var blade := view._meshes[6].surface_get_material(0) as StandardMaterial3D
	var armor_texture := body.albedo_texture
	var blade_texture := blade.albedo_texture
	for level in [1, 2, 3]:
		var label := "tier %d emission" % level
		var tint: Color = Aura.TINT[level - 1]
		view.charge_tier(level, animator)
		_advance(0.016, level)
		view.set_hit_flash(false)
		var peak := body.emission_energy_multiplier
		_check(peak > 0.0 and peak < 0.4 and _lit(tint, peak), label + " subtle tint")
		_check(body.albedo_texture == armor_texture and blade.albedo_texture == blade_texture
			and body.albedo_color == Color.WHITE and blade.albedo_color == Color.WHITE, label + " textures")
		view.set_hit_flash(true)
		_check(_lit(Color("ff7850"), 0.7), label + " hit takes priority")
		view.set_hit_flash(false)
		_check(_lit(tint, peak), label + " restore without restarting")
		_advance(0.080, level)
		var fading := blade.emission_energy_multiplier
		_check(fading > 0.0 and fading < peak and _lit(tint, fading), label + " fade")
		_advance(0.200, level)
		_check(_lit(Color.BLACK, 0.0), label + " ends while held")
	view.charge_tier(2, animator)
	_advance(0.016, 2)
	_advance(0.0, 0)
	_check(_lit(Color.BLACK, 0.0), "release clears tint")
	view.charge_tier(3, animator)
	_advance(0.016, 3)
	view.clear_charge()
	_check(_lit(Color.BLACK, 0.0), "reset immediately clears tint")
