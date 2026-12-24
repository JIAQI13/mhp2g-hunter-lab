extends SceneTree

const Motion := preload("res://scripts/leg_motion.gd")
const Target := preload("res://scripts/foot_target.gd")
const Results := preload("res://tests/results_writer.gd")
const CLIPS := ["FootStand", "FootShift", "FootRaise", "FootSpread", "FootCurl"]

var motion := Motion.new()
var checks: Array[String] = []
var failures: Array[String] = []
var measures := {}
var rig: Skeleton3D
var skin: Skin
var points: PackedVector3Array
var weights: PackedFloat32Array
var binds: PackedInt32Array
var sole := PackedInt32Array()
var groups := PackedInt32Array()
var stride: int

func check(ok: bool, label: String) -> bool:
	if ok:
		checks.append(label)
	else:
		failures.append(label)
	return ok

func _initialize() -> void:
	motion.sample("FootStand", 0.0)
	check(not motion.bind(null), "reject null")
	var empty := Skeleton3D.new()
	check(not motion.bind(empty), "reject empty skeleton")
	empty.add_bone("root")
	empty.add_bone("pelvis")
	empty.set_bone_parent(1, 0)
	check(not motion.bind(empty), "reject incomplete chains")
	motion.sample("FootRaise", 2.0)
	check(empty.get_bone_pose(0) == Transform3D.IDENTITY, "no writes after failed bind")
	empty.free()

	var path := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character/Footsie-2.glb")
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--legs-path="):
			path = arg.trim_prefix("--legs-path=")
	var installed := FileAccess.file_exists(path)
	if installed:
		_test_model(path)
		var original := measures
		measures = {}
		var target := Target.new()
		if check(target.configure(path) and target.rig != null, "load fitted training rig"):
			rig = target.rig
			motion = target._motion
			var rest: Array[Transform3D] = []
			for i in rig.get_bone_count():
				rest.append(rig.get_bone_rest(i))
			if _prepare_skin():
				_exercise(rest)
				for clip in CLIPS:
					if original.has(clip):
						check(absf(measures[clip].toe_gap_max_mm - original[clip].toe_gap_max_mm) < 0.02,
							clip + " preserve original toe clearance after fitting")
		target.free()
		original.fitted = measures
		measures = original
	elif "--require-legs" in args:
		check(false, "missing required Footsie-2.glb")
	var written := Results.write("leg_motion_results.json", {
		"installed": installed, "checks": checks, "failures": failures,
		"passed": checks.size(), "failed": failures.size(), "measures": measures})
	quit(0 if written and failures.is_empty() else 1)

func _test_model(path: String) -> void:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if not check(doc.append_from_file(path, state) == OK, "read local GLB"):
		return
	var scene := doc.generate_scene(state) as Node3D
	if not check(scene != null, "generate detached scene"):
		return
	var rigs := scene.find_children("*", "Skeleton3D", true, false)
	if check(rigs.size() == 1, "one original skeleton"):
		rig = rigs[0]
		var before := rig.transform
		var parent_before := scene.transform
		var rest: Array[Transform3D] = []
		for i in rig.get_bone_count():
			rest.append(rig.get_bone_rest(i))
		if check(motion.bind(rig), "bind original skeleton") and _prepare_skin():
			_exercise(rest)
		var intact := rig.get_bone_count() == rest.size()
		for i in rest.size():
			intact = intact and rig.get_bone_rest(i) == rest[i]
		check(intact and rig.transform == before and scene.transform == parent_before,
				"unchanged rest, skeleton and root node transforms")
	scene.free()
	motion.sample("FootStand", 0.0)

func _prepare_skin() -> bool:
	sole.clear()
	groups.clear()
	var body := rig.get_node_or_null("Fitted body") as MeshInstance3D
	if not check(body != null and body.skin != null and body.mesh != null, "original body skin"):
		return false
	skin = body.skin
	var arrays := body.mesh.surface_get_arrays(0)
	points = arrays[Mesh.ARRAY_VERTEX]
	binds = arrays[Mesh.ARRAY_BONES]
	weights = arrays[Mesh.ARRAY_WEIGHTS]
	stride = binds.size() / points.size()
	# Include every vertex below the shin in the floor test. Separately
	# identify each foot's heel and distal pads by its strongest influence.
	for v in points.size():
		if points[v].y > 0.25:
			continue
		var best := v * stride
		for k in stride:
			if weights[v * stride + k] > weights[best]:
				best = v * stride + k
		var bone := skin.get_bind_bone(binds[best])
		var name := rig.get_bone_name(bone)
		var left := name.ends_with("_l")
		var group := 0
		if name.contains("toe_02_"):
			group = 1 if left else 2
		elif name.begins_with("foot_"):
			var local := rig.get_bone_global_rest(bone).affine_inverse() * points[v]
			if local.y * (1 if left else -1) > 0.0:
				group = 3 if left else 4
		sole.append(v)
		groups.append(group)
	return check(not sole.is_empty(), "skin has sole vertices")

func _contact_mm() -> PackedFloat32Array:
	var palette: Array[Transform3D] = []
	for j in skin.get_bind_count():
		palette.append(rig.get_bone_global_pose(skin.get_bind_bone(j)) * skin.get_bind_pose(j))
	var low := PackedFloat32Array([INF, INF, INF, INF, INF])
	for n in sole.size():
		var v := sole[n]
		var y := 0.0
		for k in stride:
			var slot := v * stride + k
			if weights[slot] > 0.0:
				y += weights[slot] * (palette[binds[slot]] * points[v]).y
		low[groups[n]] = minf(low[groups[n]], 1000.0 * y)
	return low

func _at(name: String) -> Vector3:
	return rig.get_bone_global_pose(rig.find_bone(name)).origin

func _snapshot() -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	for bone in rig.get_bone_count():
		poses.append(rig.get_bone_pose(bone))
	return poses

func _exercise(rest: Array[Transform3D]) -> void:
	motion.sample("FootStand", 0.0)
	var neutral := _snapshot()
	var pelvis := _at("pelvis")
	var width := _at("foot_l").x - _at("foot_r").x
	var spread := _at("bigtoe_02_l").distance_to(_at("littletoe_02_l"))
	var toe := _at("bigtoe_02_r")
	var max_length_error := 0.0
	var max_driver_error := 0.0
	var samples := 0
	for clip in CLIPS:
		var floor_mm := INF
		var gap_mm := 0.0
		var first: Array[Transform3D]
		for frame in 121:
			var t := frame / 30.0
			motion.sample(clip, t)
			samples += 1
			if frame == 0:
				first = _snapshot()
			var low := _contact_mm()
			for y in low:
				floor_mm = minf(floor_mm, y)
			gap_mm = maxf(gap_mm, maxf(low[1], low[2]))
			var phase := t * PI * 0.5
			var dx := width * 0.38 * sin(phase) if clip == "FootShift" else 0.0
			var dz := 0.039 * (1.0 - cos(phase)) if clip == "FootRaise" else 0.0
			var error := _at("pelvis") - pelvis - Vector3(dx, 0.0, dz)
			max_driver_error = maxf(max_driver_error, Vector2(error.x, error.z).length())
			for i in rest.size():
				var parent := rig.get_bone_parent(i)
				if parent < 0:
					continue
				var length := rig.get_bone_global_pose(i).origin.distance_to(rig.get_bone_global_pose(parent).origin)
				max_length_error = maxf(max_length_error, absf(length - rest[i].origin.length()))
			if frame == 60:
				match clip:
					"FootStand":
						check(maxf(low[3], low[4]) < 1.0 and first == _snapshot(), "both heels grounded at rest")
					"FootRaise":
						measures.heel_mm = [low[3], low[4]]
						check(minf(low[3], low[4]) > 50.0, "both heels lifted")
					"FootSpread":
						check(_at("bigtoe_02_l").distance_to(_at("littletoe_02_l")) > spread + 0.005, "fan toes")
					"FootCurl":
						check(_at("bigtoe_02_r").y > toe.y + 0.005, "extend toe base during curl")
		check(first == _snapshot(), clip + " exact four-second loop")
		check(floor_mm >= 0.0 and gap_mm < 1.0, clip + " no penetration and both forefeet planted")
		measures[clip] = {"floor_min_mm": floor_mm, "toe_gap_max_mm": gap_mm}
		var peak := 1.0 if clip == "FootShift" else 2.0
		motion.sample(clip, peak)
		var full := _snapshot()
		motion.sample(clip, peak, 1.0)
		check(full == _snapshot(), clip + " default full strength")
		motion.sample(clip, peak, 0.5)
		if clip == "FootShift":
			check(absf(_at("pelvis").x - pelvis.x - 0.19 * width) < 0.00001, "half shift")
		else:
			var half := _snapshot()
			motion.sample(clip, 1.0)
			check(half == _snapshot(), clip + " half amplitude")
		motion.sample(clip, peak, 0.0)
		check(neutral == _snapshot(), clip + " zero strength returns to stand")
	measures.samples = samples
	measures.max_length_error_mm = 1000.0 * max_length_error
	measures.max_driver_error_mm = 1000.0 * max_driver_error
	check(width > 0.1 and max_driver_error < 0.00001, "pelvis follows shift and raise drivers")
	check(max_length_error < 0.00001, "bone lengths preserved")
	motion.sample("FootShift", 0.375)
	var expected := _snapshot()
	motion.sample("FootCurl", 1.57)
	check(motion.bind(rig), "rebind posed skeleton")
	motion.sample("FootShift", 8.375)
	check(expected == _snapshot(), "order-independent scrubbing and rebinding")
