extends SceneTree

const Animator = preload("res://scripts/hunter_animator.gd")
const View = preload("res://scripts/hunter_view.gd")
const Avatar = preload("res://scripts/anime_avatar.gd")
const Outfit = preload("res://scripts/anime_outfit.gd")
const Head = preload("res://scripts/anime_head.gd")
const Results = preload("res://tests/results_writer.gd")
const MAX_ERROR_CM := 0.01
const CONTACTS := ["left_palm_cm", "right_palm_cm", "left_ankle_cm", "right_ankle_cm"]
const DRAWN := {"position": Vector3(123, 0, -45), "yaw": 8192, "flags410": 8}
const MISSING := "/nonexistent.glb"
const MIXAMO := {
	"Chest": "Spine1", "UpperChest": "Spine2", "UpperArm": "Arm", "LowerArm": "ForeArm",
	"UpperLeg": "UpLeg", "LowerLeg": "Leg", "Toes": "ToeBase",
}
const FRAMES := [
	[1, 0], [3, 20], [1002, 6], [1002, 12], [1002, 20], [1002, 34], [1002, 38], [1002, 44],
	[1001, 96], [1004, 16], [1401, 56], [1401, 84], [1406, 40], [1406, 56],
	[1407, 66], [1407, 100], [1407, 140], [1428, 38], [1411, 20],
	[1003, 10], [1003, 20], [1003, 34], [1003, 40], [1431, 12], [1017, 30], [1017, 46],
]

var animator := Animator.new()
var view := View.new()
var checks := 0
var failures: Array[String] = []
var samples: Array[Dictionary] = []
var sweeps := {}
var soles_mm := {}

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures.append(label)
	return ok

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.add_child(view)
	if _check(animator.load_data(), "load") and _pose(1, 0) and _check(view.configure(animator), "configure"):
		var fallback := Avatar.build_rig()
		Head.build(fallback)
		_check(fallback.has_node("AnimeHead/Face") and fallback.has_node("AnimeHead/IndigoLocks"),
			"no external files required for fallback head")
		fallback.free()
		_exercise("preview", MISSING)
		_round_trip(false)
		_round_trip(true)
	view.free()
	var written := Results.write("avatar_retarget_results.json", {
		"checks": checks, "failures": failures, "samples": samples, "sweeps": sweeps, "soles_mm": soles_mm})
	quit(0 if written and failures.is_empty() else 1)

func _pose(clip: int, frame: int) -> bool:
	return _check(animator.set_animation(clip, 0, frame) and not animator.tick(0).is_empty(),
		"sample %d:%d" % [clip, frame])

func _original_visible(expected: bool, label: String) -> void:
	if _check(view._instances.size() == 7, label + " original parts"):
		for i in range(6):
			_check(view._instances[i].visible == expected, "%s part %d visibility" % [label, i])
			if expected:
				var mesh := view._instances[i].mesh
				_check(mesh != null and mesh.get_surface_count() > 0, "%s part %d mesh" % [label, i])
		_check(view._instances[6].visible, label + " weapon visible")

func _exercise(mode: String, path: String) -> void:
	var actual: String = view.set_avatar("auto", path)
	var expected := "preview" if mode == "preview" else "glb"
	_check(actual == expected, "%s expected %s, got %s" % [mode, expected, actual])
	_original_visible(false, mode + " selected")
	if _check(view.avatar != null and view.avatar.skeleton is Skeleton3D, mode + " skeleton"):
		var rig: Skeleton3D = view.avatar.skeleton
		if mode == "preview":
			var outfit := rig.get_node("AnimeOutfit") as MeshInstance3D
			_check(outfit.material_overlay == null, "no overlay on uncharged avatar")
			view.set_hit_flash(true)
			_check(outfit.material_overlay is ShaderMaterial, "hit feedback on skinned mesh")
			view.set_hit_flash(false)
			_check(outfit.material_overlay == null, "clear hit feedback")
			_check(rig.has_node("AnimeHead/HumanoitPortrait") == view.avatar.has_portrait
				and rig.has_node("AnimeHead/Face") != view.avatar.has_portrait, "one visible face")
			for clip in [1, 1001]:
				if _pose(clip, 0):
					view.update_pose(animator, clip != 1)
					_check_soles(rig, outfit, clip)
		else:
			_check(rig.get_bone_count() == 52, mode + " imported 52 bones")
		var initial: Array[Transform3D] = []
		var moved := false
		for spec in FRAMES:
			if not _pose(spec[0], spec[1]):
				continue
			var pose := _sample(mode, spec[0], spec[1], rig)
			if initial.is_empty():
				initial = pose
			elif not _same_pose(initial, pose):
				moved = true
		_check(moved, mode + " skeleton animates")
		if mode == "mixamo":
			_check_mixamo(rig)
		_sweep(mode)
		_charge_and_swap(mode, path)
		view.clear_charge()
	_check(view.set_avatar("original", "") == "original", mode + " switch back")
	_check(view.avatar == null, mode + " avatar cleared")
	if _pose(1, 0):
		view.update_pose(animator, false)
	_original_visible(true, mode + " restored")

func _check_soles(rig: Skeleton3D, outfit: MeshInstance3D, clip: int) -> void:
	# Reconstruct actual skinned vertices; ankle alignment alone misses floating shoes.
	var palette: Array[Transform3D] = []
	for i in outfit.skin.get_bind_count():
		var bone := outfit.skin.get_bind_bone(i)
		palette.append(rig.get_bone_global_pose(bone) * outfit.skin.get_bind_pose(i))
	var heights := [INF, INF]
	for s in outfit.mesh.get_surface_count():
		var arrays := outfit.mesh.surface_get_arrays(s)
		var rest: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var binds: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		for v in rest.size():
			var point := Vector3.ZERO
			for k in 4:
				var slot := v * 4 + k
				point += (palette[binds[slot]] * rest[v]) * weights[slot]
			var side := 0 if rest[v].x > 0 else 1
			heights[side] = minf(heights[side], (outfit.global_transform * point).y * 1000.0)
	soles_mm[str(clip)] = heights
	for height in heights:
		_check(absf(height) < 1.0, "%d:0 sole height %.3f mm" % [clip, height])

func _bone_poses(rig: Skeleton3D) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	for i in rig.get_bone_count():
		poses.append(rig.get_bone_pose(i))
	return poses

func _same_pose(a: Array[Transform3D], b: Array[Transform3D]) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if not a[i].is_equal_approx(b[i]):
			return false
	return true

func _targets(world: Array[Transform3D]) -> Array[Vector3]:
	var offset := Vector3.UP * view.lift
	return [
		(world[14] * view._main_palm) * 0.01 + offset,
		(world[18] * view._support_palm) * 0.01 + offset,
		world[5].origin * 0.01 + offset, world[8].origin * 0.01 + offset,
	]

func _sample(mode: String, clip: int, frame: int, rig: Skeleton3D) -> Array[Transform3D]:
	var label := "%s %d:%d" % [mode, clip, frame]
	var world := animator.world_pose.duplicate()
	var local := animator.pose.duplicate()
	var tracks := animator.tracks.duplicate(true)
	var frames := animator._previous_frames.duplicate()
	# Contacts are view-local metres, independent of the actor's position and yaw.
	var state := {"position": Vector3(123, 0, -45), "yaw": 8192,
		"flags410": 0 if clip in [1, 3, 1003, 1017] else 8}
	var targets := _targets(world)
	view.sync(state, animator)
	_original_visible(false, label)
	var bones := _bone_poses(rig)
	var contacts := _contacts()
	var record := {"mode": mode, "clip": clip, "frame": frame}
	for i in targets.size():
		var key: String = CONTACTS[i]
		var error := contacts[i].distance_to(targets[i]) * 100.0
		record[key] = error
		_check(error <= MAX_ERROR_CM, "%s %s %.6f" % [label, key, error])
	samples.append(record)

	view.sync(state, animator)
	_check(_same_pose(bones, _bone_poses(rig)), label + " idempotent skeleton")
	var repeated := _contacts()
	for i in contacts.size():
		_check(contacts[i].is_equal_approx(repeated[i]), "%s idempotent contact %d" % [label, i])
	_check(animator.world_pose == world and animator.pose == local, label + " source pose unchanged")
	_check(animator.tracks == tracks and animator._previous_frames == frames, label + " playback unchanged")
	return bones

func _contacts() -> Array[Vector3]:
	return [view.avatar.palm(true), view.avatar.palm(false),
		view.avatar.ankle(true), view.avatar.ankle(false)]

func _peak(peaks: Dictionary, key: String, cm: float, clip: int, frame: int) -> void:
	if not peaks.has(key) or cm > peaks[key].cm or not is_finite(cm):
		peaks[key] = {"cm": cm, "clip": clip, "frame": frame}

func _sweep(mode: String) -> void:
	var clips: Array[int] = [1002, 1003]
	for clip in range(1400, 1500):
		if animator.data.clips.has("%d:0" % clip):
			clips.append(clip)
	_check(clips.size() >= 29, mode + " draw, stow and all 27 GS primaries")
	var peaks := {}
	var count := 0
	for clip in clips:
		if not animator.set_animation(clip, 0, 0):
			_check(false, "%s missing clip pair %d" % [mode, clip])
			return
		var end := int(animator.data.clips["%d:0" % clip].end)
		for frame in range(end + 1):
			# Sample before advancing. Hold the inclusive last frame instead of looping.
			if animator.tick(0.0 if frame == end else 1.0).is_empty() or animator._previous_frames[0] != frame:
				_check(false, "%s missed %d:%d" % [mode, clip, frame])
				return
			var targets := _targets(animator.world_pose)
			view.avatar.apply_pose(animator.world_pose, view.lift, view._main_palm, view._support_palm)
			var contacts := _contacts()
			for i in targets.size():
				_peak(peaks, CONTACTS[i], contacts[i].distance_to(targets[i]) * 100.0, clip, frame)
			if clip == 1002 or clip == 1003:
				_handoff(peaks, clip, frame, contacts)
			count += 1
	sweeps[mode] = {"clips": clips, "frames": count, "max_errors": peaks}
	for key in peaks:
		var peak: Dictionary = peaks[key]
		_check(peak.cm <= MAX_ERROR_CM, "%s max %s %.6f cm at %d:%d" % [
			mode, key, peak.cm, peak.clip, peak.frame])

func _handoff(peaks: Dictionary, clip: int, frame: int, contacts: Array[Vector3]) -> void:
	# No mesh rebuild: follow the active grip through back -> right -> left and back again.
	var draw := clip == 1002
	view._build_weapon_pose(animator, draw)
	var weight := smoothstep(6, 12, frame) if draw else 1.0 - smoothstep(34, 40, frame)
	if view.weapon_in_hand != (weight > 0.0):
		_check(false, "%d:%d weapon attachment" % [clip, frame])
	var mount := view.display_weapon_mount()
	var grip := mount * view._active_grip
	if weight < 1.0:
		var attach: Dictionary = view.appearance.weapon_attachment
		var spine := animator.world_pose[int(attach.bone)]
		spine.origin = spine * View._vector(attach.translation)
		var back := (spine * view._weapon_locals[0] * view._active_grip) * 0.01 + Vector3.UP * view.lift
		var target := back.lerp(contacts[1], weight)
		_peak(peaks, "back_transfer_cm", grip.distance_to(target) * 100.0, clip, frame)
	else:
		var left := frame >= 38 if draw else frame <= 10
		var error := grip.distance_to(contacts[0 if left else 1]) * 100.0
		_peak(peaks, "left_grip_cm" if left else "right_grip_cm", error, clip, frame)

func _display_contacts(label: String, targets: Array[Vector3], show_weapon := true) -> void:
	view.sync(DRAWN, animator, show_weapon)
	var contacts := _contacts()
	for i in contacts.size():
		var error := contacts[i].distance_to(targets[i]) * 100.0
		_check(error <= MAX_ERROR_CM, "%s %s %.6f" % [label, CONTACTS[i], error])
	var grip := view.display_weapon_mount() * view._rear_grip
	_check(grip.distance_to(contacts[0]) * 100.0 <= MAX_ERROR_CM, label + " displayed grip")
	_check(view.weapon_in_hand and view._instances[6].visible == show_weapon, label + " weapon mode")

func _charge_and_swap(mode: String, path: String) -> void:
	if not _pose(1401, 56):
		return
	var locked := _targets(animator.world_pose)
	view.charge_tier(1, animator)
	if not _pose(1401, 84):
		return
	var world := animator.world_pose.duplicate()
	var tracks := animator.tracks.duplicate(true)
	var live := _targets(world)
	_check(locked[0].distance_to(live[0]) > 0.001, mode + " distinct charge frames")
	# At the first tier's 40 ms peak the captured arms rise 2.2 cm, feet stay locked.
	view.advance_charge(0.040, 1)
	for i in 2:
		locked[i] += Vector3.UP * 0.022
	_display_contacts(mode + " locked shrug", locked)
	var mount := view.display_weapon_mount()
	var sim := view.sample_weapon_mount(DRAWN, animator)
	_check(not mount.basis.is_equal_approx(sim.basis), mode + " distinct locked and live orientations")
	_check((sim * view._rear_grip).distance_to(live[0]) * 100.0 <= MAX_ERROR_CM,
		mode + " simulation samples live grip")
	_display_contacts(mode + " repaint with original blade hidden", locked, false)
	_check(view.display_weapon_mount().is_equal_approx(mount), mode + " restored display mount")

	# Replacing a rig while frozen must not recapture the live pose or restart the tier.
	if mode != "preview":
		var old := view.avatar
		if not _check(view.set_avatar("auto", MISSING) == "preview" and view.avatar != null,
				mode + " swap to preview"):
			return
		_check(not is_instance_valid(old), mode + " detached old avatar")
		_display_contacts(mode + " preview during lock", locked, false)
		if not _check(view.set_avatar("auto", path) == "glb" and view.avatar != null,
				mode + " swap back to GLB"):
			return
		_display_contacts(mode + " reloaded during lock", locked)

	view.advance_charge(0.019, 1)
	_display_contacts(mode + " 59ms", _targets(view._charge.display(world)))
	_check(view.display_weapon_mount().basis.is_equal_approx(mount.basis), mode + " still locked at 59ms")
	view.advance_charge(0.001, 1)
	_display_contacts(mode + " 60ms", _targets(view._charge.display(world)))
	_check(view.display_weapon_mount().basis.is_equal_approx(sim.basis), mode + " unlocked orientation")
	view.advance_charge(0.060, 1)
	view.charge_tier(2, animator)
	view.advance_charge(0.140, 2)
	var shaking := _targets(view._charge.display(world))
	_check(absf(shaking[0].x - live[0].x) > 0.001, mode + " second tier tremor")
	_display_contacts(mode + " tremor", shaking)
	view.advance_charge(0.0, 0)
	view.set_shoulder(1.0)
	var lean := _targets(view._charge.display(world))
	_check(lean[0].distance_to(live[0]) > 0.01 and lean[2] == live[2] and lean[3] == live[3],
		mode + " shoulder moves hands, not feet")
	_display_contacts(mode + " shoulder", lean)
	view.clear_charge()
	_display_contacts(mode + " cleared", live)
	_check(animator.world_pose == world and animator.tracks == tracks, mode + " feedback is display-only")

func _rotate_rests(rig: Skeleton3D) -> void:
	# Change each joint's coordinate frame, not its model-space position.
	var rests: Array[Transform3D] = []
	for i in rig.get_bone_count():
		var rest := rig.get_bone_global_rest(i)
		rest.basis = Basis.from_euler(Vector3(0.17 * (1 + i % 3), -0.31, 0.23 * (1 + i % 2)))
		rests.append(rest)
	for i in rests.size():
		var parent := rig.get_bone_parent(i)
		rig.set_bone_rest(i, rests[parent].affine_inverse() * rests[i] if parent >= 0 else rests[i])
	rig.reset_bone_poses()

func _rename_mixamo(rig: Skeleton3D) -> void:
	# Outfit looks up Godot names but its skin binds by index.
	for i in rig.get_bone_count():
		var key := String(rig.get_bone_name(i))
		var side := "Left" if key.begins_with("Left") else "Right" if key.begins_with("Right") else ""
		var part := key.trim_prefix(side)
		var prefix := "mixamorig_" if side == "Right" else "mixamorig"
		rig.set_bone_name(i, prefix + side + String(MIXAMO.get(part, part)))

func _check_mixamo(rig: Skeleton3D) -> void:
	# Test the scene path independently of palm()/ankle() and the avatar's conversion matrix.
	var to_view := view.global_transform.affine_inverse() * rig.global_transform
	var targets := _targets(animator.world_pose)
	for i in 2:
		var prefix := "mixamorigLeft" if i == 0 else "mixamorig_Right"
		var hand := rig.find_bone(prefix + "Hand")
		var forearm := rig.find_bone(prefix + "ForeArm")
		var foot := rig.find_bone(prefix + "Foot")
		if not _check(hand >= 0 and forearm >= 0 and foot >= 0, prefix + " imported names"):
			continue
		var rest := rig.get_bone_global_rest(hand)
		_check(not rest.basis.is_equal_approx(Basis.IDENTITY), prefix + " rotated hand rest")
		var knuckle := rig.get_bone_global_rest(rig.find_bone(prefix + "HandMiddle1")).origin
		var palm := to_view * rig.get_bone_global_pose(hand) * (rest.basis.inverse() * (knuckle - rest.origin) * 0.8)
		var ankle := to_view * rig.get_bone_global_pose(foot).origin
		_check(palm.distance_to(targets[i]) * 100.0 <= MAX_ERROR_CM, prefix + " scene palm")
		_check(ankle.distance_to(targets[i + 2]) * 100.0 <= MAX_ERROR_CM, prefix + " scene ankle")

func _add_fingers(rig: Skeleton3D, mixamo: bool) -> void:
	for side in ["Left", "Right"]:
		var along := Vector3(0.8 if side == "Left" else -0.8, -0.6, 0)
		for digit in ["Thumb", "Index", "Middle", "Ring", "Little"]:
			var parent := rig.find_bone(side + "Hand")
			var parts := ["Proximal", "Intermediate", "Distal"]
			if digit == "Thumb":
				parts = ["Metacarpal", "Proximal", "Distal"]
			for i in 3:
				var suffix: String = digit + parts[i]
				if mixamo:
					suffix = "Hand" + ("Pinky" if digit == "Little" else digit) + str(i + 1)
				var bone := rig.add_bone(side + suffix)
				rig.set_bone_parent(bone, parent)
				rig.set_bone_rest(bone, Transform3D(Basis.IDENTITY, along * (0.10 if i == 0 else 0.03)))
				parent = bone
	rig.reset_bone_poses()

func _round_trip(mixamo: bool) -> void:
	# Export only the rest rig and its skinned outfit, not the preview's head attachment.
	var scene := Node3D.new()
	scene.name = "RetargetFixture"
	var rig := Avatar.build_rig()
	_add_fingers(rig, mixamo)
	var parent := scene
	if mixamo:
		parent = Node3D.new()
		parent.name = "ExportAxes"
		parent.transform = Transform3D(Basis.from_euler(Vector3(0.41, -0.68, 0.12)), Vector3(0.5, 1, -2))
		scene.add_child(parent)
		parent.owner = scene
		_rotate_rests(rig)
	parent.add_child(rig)
	Outfit.build(rig)
	if mixamo:
		_rename_mixamo(rig)
	rig.owner = scene
	for child in rig.get_children():
		child.owner = scene
	root.add_child(scene)
	var path := ProjectSettings.globalize_path("user://avatar_retarget_%d_%d.glb" % [
		OS.get_process_id(), Time.get_ticks_usec()])
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(scene, state)
	if _check(err == OK, "GLB append: " + error_string(err)):
		err = doc.write_to_filesystem(state, path)
		_check(err == OK, "GLB write: " + error_string(err))
	scene.free()
	if err == OK:
		_exercise("mixamo" if mixamo else "glb", path)
	if FileAccess.file_exists(path):
		_check(DirAccess.remove_absolute(path) == OK, "remove GLB fixture")
