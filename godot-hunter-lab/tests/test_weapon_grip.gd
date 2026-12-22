extends SceneTree

const Animator = preload("res://scripts/hunter_animator.gd")
const View = preload("res://scripts/hunter_view.gd")
const Results = preload("res://tests/results_writer.gd")
var animator := Animator.new()
var view := View.new()
var checks := 0
var failures: Array[String] = []
var samples: Array[Dictionary] = []

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures.append(label)
	return ok

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var asset_i := args.find("--appearance-path")
	var path := args[asset_i + 1] if asset_i >= 0 and asset_i + 1 < args.size() else "res://assets/hunter_appearance.json"
	if _check(animator.load_data(), "load") and _pose(1, 0) and _check(view.configure(animator, path), "configure"):
		_run()
	var packs := []
	for part in view.appearance.get("parts", []):
		packs.append(int(part.pack_id))
	view.free()
	var written := Results.write("weapon_grip_results.json", {
		"packs": packs, "checks": checks, "failures": failures, "samples": samples})
	quit(0 if written and failures.is_empty() else 1)

func _pose(clip: int, frame: int) -> bool:
	return _check(animator.set_animation(clip, 0, frame) and not animator.tick(0).is_empty(),
		"sample %d:%d" % [clip, frame])

func _run() -> void:
	for spec in [[1001, 0], [1001, 96], [1004, 16], [1401, 56], [1406, 40], [1406, 56],
			[1407, 100], [1407, 140], [1428, 24], [1428, 38], [1428, 60], [1411, 20]]:
		if _pose(spec[0], spec[1]):
			_drawn("%d:%d" % spec, spec[0] not in [1407, 1411])
	for spec in [[1, 0], [3, 20], [28, 12]]:
		if _pose(spec[0], spec[1]):
			_back("%d:%d" % spec)
	if view.appearance.parts[6].pack_id == 3408:
		_handoff_contacts()
	view.hand_grip_adjustment = false
	view.update_pose(animator, true)
	var attach: Dictionary = view.appearance.weapon_attachment
	var original: Transform3D = animator.world_pose[int(attach.bone)]
	original.origin = original * View._vector(attach.translation)
	_check(view.weapon_pose[0].is_equal_approx(original * view._weapon_locals[0]), "raw attachment")
	_check(view.weapon_pose[2].is_equal_approx(view.weapon_pose[1] * view._weapon_locals[2]), "raw node 2")

# At the end of the wrap a centreline test alone cannot distinguish an
# actual grip from a hand floating just beyond the guard.
func _handoff_contacts() -> void:
	for window in [[1002, 12, 44, 38], [1431, 4, 40, 16], [1410, 0, 24, 8],
			[1003, 0, 34, 10], [1017, 0, 40, 16]]:
		var drawing: bool = window[0] not in [1003, 1017]
		for t in range(window[1], window[2] + 1, 2):
			if not _pose(window[0], t):
				continue
			view.update_pose(animator, drawing)
			for bone in [18, 14]:
				if bone == 14 and (t < window[3] if drawing else t > window[3]):
					continue
				var label := "%d:%d palm %d" % [window[0], t, bone]
				var palm := _palm(bone)
				_check(palm.distance_to(_grip_center(palm, label)) < 2.0, label + " shaft centre")
	# In a guard the right glove leaves the handle to brace the blade.
	if not _pose(1, 0) or not _check(animator.set_animation(1412, 3, 0), "guard draw"):
		return
	for i in range(13):
		animator.tick(2.0)
		var t := animator._previous_frames[0]
		if t < 6:
			continue
		view.update_pose(animator, true)
		var palm := _palm(18 if t < 10 else 14)
		var label := "guard 1412:%.1f" % t
		_check(palm.distance_to(_grip_center(palm, label)) < 2.0, label + " shaft centre")

# Use the skinned glove, excluding the wrist seam and fingertips. All distances
# below are in cm, in the same model space as the animator.
func _palm(bone: int) -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for i in range(view._surfaces.size()):
		var surface: Dictionary = view._surfaces[i]
		if surface.part != 4:
			continue
		for j in range(surface.vertices.size()):
			var influences: Array = surface.vertices[j]
			if influences.size() == 1 and influences[0].bone == bone:
				var x := absf(influences[0].local_bind.x)
				if x > 4.0 and x < 14.0:
					sum += view.vertices[i][j] * 100.0
					count += 1
	_check(count > 0, "glove vertices %d" % bone)
	return sum / maxi(1, count)

# Read the visible end caps and cutting edge, not the weapon root. The local
# axes only select extrema; the positions come from the actual skinned mesh.
func _geometry() -> Dictionary:
	var basis := view.weapon_pose[0].basis.orthonormalized()
	var tail := Vector3.ZERO
	var tip := Vector3.ZERO
	var edge := Vector3.ZERO
	var low := INF
	var high := -INF
	var left := INF
	var points := PackedVector3Array()
	for i in range(view._surfaces.size()):
		if view._surfaces[i].part == 6:
			points.append_array(view.vertices[i])
	for point in points:
		var p := point * 100.0
		low = minf(low, p.dot(basis.z))
		high = maxf(high, p.dot(basis.z))
	var n_tail := 0
	var n_tip := 0
	for point in points:
		var p := point * 100.0
		if p.dot(basis.z) > (low + high) / 2.0 and p.dot(basis.x) < left:
			left = p.dot(basis.x)
			edge = p
		if p.dot(basis.z) < low + 0.1:
			tail += p
			n_tail += 1
		if p.dot(basis.z) > high - 0.1:
			tip += p
			n_tip += 1
	_check(n_tail > 0 and n_tip > 0, "visible caps")
	return {"tail": tail / maxi(1, n_tail), "tip": tip / maxi(1, n_tip), "edge": edge}

# The pommel is asymmetric and the guard extends alongside the handle. Only
# the nearest four intersections bound the grip, not the entire section.
func _grip_center(palm: Vector3, label: String) -> Vector3:
	var basis := view.weapon_pose[0].basis.orthonormalized()
	var center := palm
	for radial in [basis.x, -basis.x, basis.y, -basis.y]:
		var distance := INF
		for i in range(view._surfaces.size()):
			if view._surfaces[i].part != 6:
				continue
			var indices: PackedInt32Array = view._surfaces[i].indices
			var pts := view.vertices[i]
			for j in range(0, indices.size(), 3):
				var point = Geometry3D.segment_intersects_triangle(palm, palm + radial * 4.0,
					pts[indices[j]] * 100.0, pts[indices[j+1]] * 100.0, pts[indices[j+2]] * 100.0)
				if point != null:
					distance = minf(distance, palm.distance_to(point))
		if not _check(distance > 0.4 and distance <= 4.0, label + " inside handle mesh: " + str(radial)):
			return palm
		center += radial * (0.5 * distance)
	return center

func _drawn(label: String, two_hands: bool) -> void:
	view.update_pose(animator, true)
	var g := _geometry()
	var blade: Vector3 = (g.tip - g.tail).normalized()
	var axis := view.weapon_pose[0].basis.z.normalized()
	var hand := animator.world_pose[14].basis.orthonormalized()
	var main := _palm(14)
	var support := _palm(18)
	var along: float = (main - g.tail).dot(axis)
	var second: float = (support - g.tail).dot(axis)
	var center := _grip_center(main, label + " main")
	var main_error := main.distance_to(center)
	var support_error := (support - center).slide(axis).length()
	var edge: Vector3 = (g.edge - g.tail).slide(axis).normalized()
	_check(along > 8.0 and along < 30.0 and main_error < 2.0, label + " rear grip")
	if view.appearance.parts[6].pack_id == 3408:
		_check(along > 12.0 and along < 17.0, label + " rear hand on narrow wrap")
	_check(blade.dot(hand.z) > 0.97 and edge.dot(hand.x) > 0.95, label + " blade direction/roll")
	if two_hands:
		var front := _grip_center(support, label + " support")
		_check(support.distance_to(front) < 3.0, label + " front section center")
		_check(second > along + 10.0 and second < 85.0 and support_error < 3.0, label + " forward grip")
	else:
		_check(axis.dot(hand.z) > 0.999 and support_error > 10.0, label + " released support hand")
	_check(main.distance_to(view.weapon_grip) < 2.0, label + " reported grip")
	samples.append({"pose": label, "main_cm": main_error, "support_cm": support_error,
		"two_hands": two_hands, "along_cm": [along, second], "blade_dot": blade.dot(hand.z), "edge_dot": edge.dot(hand.x)})

func _back(label: String) -> void:
	view.update_pose(animator, false)
	var g := _geometry()
	var spine := animator.world_pose[10]
	var tail: Vector3 = spine.affine_inverse() * g.tail
	var tip: Vector3 = spine.affine_inverse() * g.tip
	var exposed: float = (view.weapon_pose[0].origin - g.tail).dot(view.weapon_pose[0].basis.z.normalized())
	if view.appearance.parts[6].pack_id == 3408:
		_check(exposed > 65.0 and exposed < 70.0, label + " uncompressed bone-1 handle")
	else:
		_check(exposed > 24.0 and exposed < 40.0, label + " exposed handle")
	_check(tail.y > 35.0 and tip.y < -30.0 and tail.x < 0.0 and tip.x > 0.0, label + " diagonal across spine")
	_check(tail.z < -10.0 and tip.z < -10.0 and absf(tail.z - tip.z) < 6.0, label + " behind torso")
	_check(absf(view.weapon_pose[0].basis.y.normalized().dot(spine.basis.z.normalized())) > 0.97, label + " flat on back")
	samples.append({"pose": label, "tail": str(tail), "tip": str(tip), "exposed_cm": exposed})
