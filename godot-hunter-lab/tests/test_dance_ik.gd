extends SceneTree

const Target := preload("res://scripts/foot_target.gd")
const Results := preload("res://tests/results_writer.gd")
const START := {"left":Vector3(0.55, 0, -1.35), "right":Vector3(2.2, 0, 0),
	"left_pitch":0.0, "right_pitch":0.0, "weight":0.5, "dip":0.0}
const LANDINGS := [Vector3(-0.38, 0, 1.35), Vector3(-2.2, 0, 0), Vector3(-0.55, 0, -1.35),
	Vector3(0.38, 0, 1.35), Vector3(2.2, 0, 0), Vector3(0.55, 0, -1.35)]

var checks := 0
var failures: Array[String] = []
var measures := {"samples":0, "ball_xz_mm":0.0, "planted_mm":0.0, "link_mm":0.0, "pitch_deg":0.0,
	"sole_min_mm":INF, "sole_max_mm":-INF, "toe_max_mm":-INF, "flat_heel_max_mm":-INF,
	"raised_heel_min_mm":INF, "flex_min_deg":INF, "flex_max_deg":0.0,
	"knee_forward_min_m":INF, "knee_gap_min_m":INF, "shin_gap_min_m":INF}
var target := Target.new()
var rig: Skeleton3D
var skin: Skin
var vertices: PackedVector3Array
var weights: PackedFloat32Array
var binds: PackedInt32Array
var sole := PackedInt32Array()
var groups := PackedInt32Array()

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures.append(label)
	return ok

func run() -> void:
	var stage := Node3D.new()
	stage.position = Vector3(0, 0, 2.75)
	root.add_child(stage)
	stage.add_child(target)
	var path := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character/Footsie-2.glb")
	var installed := FileAccess.file_exists(path)
	var available := check(target.has_method("pose_dance"), "missing FootTarget.pose_dance")
	if available:
		target.call("pose_dance", START)
		check(target.get_child_count() == 0, "no rig, no dance")
	if installed:
		if check(target.configure(path) and target.rig != null, "load fitted Footsie-2"):
			rig = target.rig
			if available:
				exercise()
	elif "--require-legs" in OS.get_cmdline_user_args():
		check(false, "missing required Footsie-2.glb")
	stage.free()
	var ok := Results.write("dance_ik_results.json", {"local_model":installed,
		"checks":checks, "failures":failures, "measures":measures})
	quit(0 if ok and failures.is_empty() else 1)

func point(bone: String) -> Vector3:
	return rig.global_transform * rig.get_bone_global_pose(rig.find_bone(bone)).origin

func prepare_sole() -> void:
	var body := rig.get_node("Fitted body") as MeshInstance3D
	skin = body.skin
	var arrays := body.mesh.surface_get_arrays(0)
	vertices = arrays[Mesh.ARRAY_VERTEX]
	weights = arrays[Mesh.ARRAY_WEIGHTS]
	binds = arrays[Mesh.ARRAY_BONES]
	# Identify each pad in the standing mesh, before the legs cross.
	for i in vertices.size():
		if vertices[i].y > 0.25:
			continue
		var best := i * 4
		for k in range(best + 1, best + 4):
			if weights[k] > weights[best]:
				best = k
		var bone := skin.get_bind_bone(binds[best])
		var joint := rig.get_bone_name(bone)
		var group := 0 if joint.ends_with("_l") else 3
		if joint.contains("toe_02_"):
			group += 1
		elif joint.begins_with("foot_") and vertices[i].z < rig.get_bone_global_rest(bone).origin.z:
			group += 2
		sole.append(i)
		groups.append(group)

func floor_heights() -> PackedFloat32Array:
	var palette: Array[Transform3D] = []
	for i in skin.get_bind_count():
		palette.append(rig.get_bone_global_pose(skin.get_bind_bone(i)) * skin.get_bind_pose(i))
	var low := PackedFloat32Array([INF, INF, INF, INF, INF, INF])
	for n in sole.size():
		var v := sole[n]
		var p := Vector3.ZERO
		for i in range(4 * v, 4 * v + 4):
			if weights[i] > 0.0:
				p += weights[i] * (palette[binds[i]] * vertices[v])
		low[groups[n]] = minf(low[groups[n]], (rig.global_transform * p).y)
	return low

func sample(pose: Dictionary) -> void:
	target.call("pose_dance", pose)
	measures.samples += 1
	var zones := target.volumes()
	if not check(zones.size() == 36, "36 moving capsules"):
		return
	var low := floor_heights()
	for i in 2:
		var suffix := "_l" if i == 0 else "_r"
		var goal: Vector3 = target.global_transform * (pose.left if i == 0 else pose.right)
		var pitch: float = pose.left_pitch if i == 0 else pose.right_pitch
		var ball := point("ball" + suffix)
		var foot := point("foot" + suffix)
		var knee := point("calf" + suffix)
		var hip := point("thigh" + suffix)
		var delta := ball - goal
		measures.ball_xz_mm = maxf(measures.ball_xz_mm, Vector2(delta.x, delta.z).length() * 1000)
		var arm := ball - foot
		var rest := rig.get_bone_global_rest(rig.find_bone("ball" + suffix)).origin \
			- rig.get_bone_global_rest(rig.find_bone("foot" + suffix)).origin
		var angle := atan2(-arm.y, -arm.z) - atan2(-rest.y, rest.z)
		measures.pitch_deg = maxf(measures.pitch_deg, absf(rad_to_deg(angle) - pitch))
		var upper := knee - hip
		var lower := foot - knee
		var flex := rad_to_deg(upper.angle_to(lower))
		measures.flex_min_deg = minf(measures.flex_min_deg, flex)
		measures.flex_max_deg = maxf(measures.flex_max_deg, flex)
		var bend := knee - Geometry3D.get_closest_point_to_segment(knee, hip, foot)
		measures.knee_forward_min_m = minf(measures.knee_forward_min_m, -bend.z)
		measures.link_mm = maxf(measures.link_mm, 1000 * maxf(absf(upper.length() - 0.453 * 11),
			absf(lower.length() - 0.424 * 11)))
		check(zones[i * 10 + 9].a.distance_to(foot) < 0.0001
			and zones[20 + i * 8 + 3].b.distance_to(knee) < 0.0001, "zones track ankle and knee " + suffix)
		var toe := (low[i * 3 + 1] - goal.y) * 1000
		var heel := (low[i * 3 + 2] - goal.y) * 1000
		var gap := minf((low[i * 3] - goal.y) * 1000, minf(toe, heel))
		measures.sole_min_mm = minf(measures.sole_min_mm, gap)
		measures.sole_max_mm = maxf(measures.sole_max_mm, gap)
		measures.toe_max_mm = maxf(measures.toe_max_mm, toe)
		if pitch == 0.0:
			measures.flat_heel_max_mm = maxf(measures.flat_heel_max_mm, heel)
		if pitch == 25.0:
			measures.raised_heel_min_mm = minf(measures.raised_heel_min_mm, heel)
	measures.knee_gap_min_m = minf(measures.knee_gap_min_m, point("calf_l").distance_to(point("calf_r")))
	var shins := Geometry3D.get_closest_points_between_segments(point("foot_l"), point("calf_l"),
		point("foot_r"), point("calf_r"))
	measures.shin_gap_min_m = minf(measures.shin_gap_min_m, shins[0].distance_to(shins[1]))

func exercise() -> void:
	prepare_sole()
	var initial := rig.global_transform
	var training := target.volumes()
	target.advance_motion()
	var next := target.volumes()
	target.rewind()
	sample(START)
	var first := target.volumes()
	check(first != training and target.transform == Transform3D.IDENTITY
		and rig.global_basis.z.normalized().is_equal_approx(Vector3.FORWARD),
		"dance faces -Z")
	var pose := START.duplicate()
	pose.weight = 1.0
	sample(pose)
	var left := point("pelvis")
	pose.dip = 0.42
	sample(pose)
	measures.dip_mm = (left.y - point("pelvis").y) * 1000
	check((left - point("pelvis")).distance_to(Vector3.UP * 0.42) < 0.00001, "dip in stage metres")
	pose.weight = 0.0
	sample(pose)
	check(point("pelvis").x > left.x + 1.0, "weight transfers between feet")
	for step in LANDINGS.size():
		var swing := "right" if step % 2 == 0 else "left"
		var start: Vector3 = pose[swing]
		# Grounded transfers include heel rolls on both sides of the cross.
		for frame in 11:
			var weight := frame / 10.0
			pose.weight = weight if swing == "right" else 1.0 - weight
			pose.left_pitch = 25.0 * (1.0 - pose.weight)
			pose.right_pitch = 25.0 * pose.weight
			pose.dip = 0.0
			sample(pose)
		pose.left_pitch = 0.0
		pose.right_pitch = 0.0
		pose.weight = 1.0 if swing == "right" else 0.0
		var support := "bigtoe_02_l" if swing == "right" else "bigtoe_02_r"
		var planted := Vector3.ZERO
		for frame in 21:
			var t := frame / 20.0
			var lift := 4.0 * t * (1.0 - t)
			pose[swing] = start.lerp(LANDINGS[step], t) + Vector3.UP * (1.1 * lift)
			pose[swing + "_pitch"] = 25.0 * lift
			pose.dip = 0.42 * lift
			sample(pose)
			if frame == 0:
				planted = point(support)
			measures.planted_mm = maxf(measures.planted_mm, 1000 * planted.distance_to(point(support)))
	check(measures.ball_xz_mm < 0.1 and measures.pitch_deg < 0.01 and measures.planted_mm < 0.1,
		"ball lock, heel pitch and stationary support toe")
	check(measures.sole_min_mm >= 0.0 and measures.sole_max_mm < 1.0, "sole follows ground and lift")
	check(measures.toe_max_mm < 1.0 and measures.flat_heel_max_mm < 3.0
		and measures.raised_heel_min_mm > 500.0, "toe pads stay down while heels roll up")
	check(measures.link_mm < 0.1 and measures.flex_min_deg > 4.0 and measures.flex_max_deg < 100.0
		and measures.knee_forward_min_m > 0.1, "fixed links and forward knee flexion")
	check(measures.knee_gap_min_m > 2 * 0.056 * 11 and measures.shin_gap_min_m > 0.85,
		"crossed steps leave room for both knees and shins")
	target.call("pose_dance", START)
	check(target.volumes() == first, "no accumulated drift after mirror cycle")
	target.rewind()
	check(rig.global_transform == initial and target.volumes() == training, "exact training rewind")
	target.advance_motion()
	check(target.volumes() == next, "unchanged first training tick after dance")
