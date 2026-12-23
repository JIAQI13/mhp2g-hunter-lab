extends "res://tests/test_avatar_retarget.gd"

const MODEL := "res://assets/desert_mercenary.glb"
const MODE := "mercenary"
const PALM_RADIUS_CM := 4.0
const POSES := [
	[1002, 9], [1002, 20], [1002, 36], [1002, 38], # Back, right hand, handoff, left hand.
	[1001, 96], [1401, 56], [1401, 84], [1407, 100], [1003, 20],
]

var actual := ""
var textured := 0
var palm_mesh_cm := {}
var grip_peaks := {}
var feet := [INF, INF]

# Reuse the SceneTree runner's contact probes, not its synthetic GLB fixtures.
func _run() -> void:
	root.add_child(view)
	_check(FileAccess.file_exists(MODEL), "missing " + MODEL)
	if _check(animator.load_data(), "load") and _pose(1, 0) and _check(view.configure(animator), "configure"):
		actual = view.set_avatar(MODE)
		if _check(actual == MODE, "expected mercenary, got " + actual) and _check(
				view.avatar != null and view.avatar.skeleton != null, "mercenary skeleton"):
			_exercise_model(view.avatar.skeleton)
			_restore()
	view.free()
	var written := Results.write("mercenary_results.json", {
		"checks": checks, "failures": failures, "actual_mode": actual,
		"textured_surfaces": textured, "soles_mm": soles_mm, "palm_mesh_cm": palm_mesh_cm,
		"samples": samples, "grip": grip_peaks, "sweeps": sweeps})
	quit(0 if written and failures.is_empty() else 1)

func _exercise_model(rig: Skeleton3D) -> void:
	_check(view.avatar.is_visible_in_tree() and not rig.has_node("AnimeOutfit"), "no preview fallback")
	_sample(MODE, 1, 0, rig)
	for node in view.avatar.find_children("*", "MeshInstance3D", true, false):
		var part := node as MeshInstance3D
		if part.is_visible_in_tree() and part.skin != null and part.mesh != null:
			_check(part.get_node_or_null(part.skeleton) == rig and _inspect_skin(part, rig),
				"invalid skin, weights or binds: " + str(part.name))
	_check(textured > 0, "visible skinned surface with albedo texture and UVs")
	for side in ["left", "right"]:
		if _check(palm_mesh_cm.has(side), side + " hand has weighted vertices"):
			_check(palm_mesh_cm[side] <= PALM_RADIUS_CM,
				"%s palm to nearest hand vertex %.3f cm" % [side, palm_mesh_cm[side]])
	if _check(is_finite(feet[0]) and is_finite(feet[1]), "both feet influence mesh"):
		soles_mm["1:0"] = {"left": feet[0], "right": feet[1]}
		for height in feet:
			_check(absf(height) < 1.0, "idle sole height %.3f mm" % height)
	view.set_hit_flash(true)
	for part in view.avatar._surfaces:
		_check(part.material_overlay is ShaderMaterial, "mercenary hit flash")
	view.set_hit_flash(false)
	for part in view.avatar._surfaces:
		_check(part.material_overlay == null, "mercenary clears hit flash")

	# The sweep only updates the weapon during handoffs. Finish with synced samples for _restore().
	_sweep(MODE)
	if sweeps.has(MODE):
		var sweep: Dictionary = sweeps[MODE]
		_check(sweep.clips.size() == 29 and sweep.frames == 2015,
			"expected 29 clips / 2015 frames, got %d / %d" % [sweep.clips.size(), sweep.frames])

	for spec in POSES:
		if not _pose(spec[0], spec[1]):
			continue
		_sample(MODE, spec[0], spec[1], rig)
		if spec[0] in [1002, 1003]:
			_handoff(grip_peaks, spec[0], spec[1], _contacts())
		else:
			var grip := view.display_weapon_mount() * view._rear_grip
			_peak(grip_peaks, "combat_grip_cm", grip.distance_to(view.avatar.palm(true)) * 100.0, spec[0], spec[1])
	for key in grip_peaks:
		var peak: Dictionary = grip_peaks[key]
		_check(peak.cm <= MAX_ERROR_CM, "%s %.6f cm at %d:%d" % [key, peak.cm, peak.clip, peak.frame])

func _inspect_skin(part: MeshInstance3D, rig: Skeleton3D) -> bool:
	# GLB skins can address bones by name, and their bind order need not match the rig.
	var palette: Array[Transform3D] = []
	var joints := PackedInt32Array()
	var to_view := view.global_transform.affine_inverse() * rig.global_transform
	for i in part.skin.get_bind_count():
		var label := part.skin.get_bind_name(i)
		var bone := rig.find_bone(label) if label != &"" else part.skin.get_bind_bone(i)
		if bone < 0 or bone >= rig.get_bone_count():
			return false
		joints.append(bone)
		palette.append(to_view * rig.get_bone_global_pose(bone) * part.skin.get_bind_pose(i))
	var ids := view.avatar._ids
	var foot_side := {ids.LeftFoot: 0, ids.LeftToes: 0, ids.RightFoot: 1, ids.RightToes: 1}
	var hand_side := {ids.LeftHand: "left", ids.RightHand: "right"}
	var palms := {"left": view.avatar.palm(true), "right": view.avatar.palm(false)}
	for s in part.mesh.get_surface_count():
		var arrays := part.mesh.surface_get_arrays(s)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var mat := part.get_active_material(s) as BaseMaterial3D
		if mat and mat.albedo_texture and mat.albedo_texture.get_width() > 1 and mat.albedo_texture.get_height() > 1:
			if arrays[Mesh.ARRAY_TEX_UV] != null and arrays[Mesh.ARRAY_TEX_UV].size() == points.size():
				textured += 1
		if points.is_empty() or arrays[Mesh.ARRAY_BONES] == null or arrays[Mesh.ARRAY_WEIGHTS] == null:
			return false
		var binds: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var stride := 8 if binds.size() == points.size() * 8 else 4
		if binds.size() != points.size() * stride or weights.size() != binds.size():
			return false
		for v in points.size():
			var point := Vector3.ZERO
			var total := 0.0
			var side := -1
			var dominant := -1
			var strongest := 0.0
			for k in stride:
				var slot := v * stride + k
				var w := weights[slot]
				if w == 0.0:
					continue
				var index := binds[slot]
				if not is_finite(w) or w < 0.0 or index < 0 or index >= joints.size():
					return false
				if w > strongest:
					strongest = w
					dominant = joints[index]
				side = foot_side.get(joints[index], side)
				point += (palette[index] * points[v]) * w
				total += w
			if absf(total - 1.0) > 0.002 or not point.is_finite():
				return false
			if side >= 0:
				feet[side] = minf(feet[side], point.y * 1000.0)
			# Ignore incidental hand weights on nearby sleeves or torso vertices.
			if hand_side.has(dominant):
				var hand: String = hand_side[dominant]
				var cm := point.distance_to(palms[hand]) * 100.0
				palm_mesh_cm[hand] = minf(palm_mesh_cm.get(hand, INF), cm)
	return true

func _restore() -> void:
	var old := view.avatar
	var mount := view.display_weapon_mount()
	var tracks := animator.tracks.duplicate(true)
	_check(view.set_avatar("preview") == "preview" and view.avatar != null
		and view.avatar.skeleton.has_node("AnimeOutfit"), "restore native preview")
	_check(not is_instance_valid(old), "mercenary removed")
	_check(view.set_avatar("original") == "original" and view.avatar == null, "restore original")
	view.update_pose(animator, false)
	_original_visible(true, "restored")
	_check(animator.tracks == tracks and view.display_weapon_mount().is_equal_approx(mount),
		"switch preserves playback and weapon mount")
