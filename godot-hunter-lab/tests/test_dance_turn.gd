extends SceneTree

const Target := preload("res://scripts/foot_target.gd")
const DanceShow := preload("res://scripts/dance_show.gd")
const Results := preload("res://tests/results_writer.gd")
const PHRASES := ["moon", "side", "spin"]
const METRICS := {"samples":0, "body_deg":0.0, "forefoot_deg":0.0, "ball_mm":0.0,
	"knee_forward_m":INF, "knee_gap_m":INF, "flex_min_deg":INF, "flex_max_deg":0.0,
	"sole_min_mm":INF, "sole_max_mm":-INF, "toe_max_mm":-INF,
	"floor_min_mm":INF, "ground_max_mm":-INF, "lift_max_m":0.0}
const STANCE := {"left":Vector3(-1.1, 0, -0.6), "right":Vector3(1.25, 0, 0.25),
	"left_pitch":25.0, "right_pitch":18.0, "weight":0.62, "dip":0.24}

var target := Target.new()
var rig: Skeleton3D
var skin: Skin
var vertices: PackedVector3Array
var binds: PackedInt32Array
var weights: PackedFloat32Array
var sole := PackedInt32Array()
var groups := PackedInt32Array()
var checks := 0
var failures: Array[String] = []
var show := {}
var measures := METRICS.merged({"pivot_mm":0.0, "zone_mm":0.0, "foot_mm":0.0})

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
	if installed:
		if check(target.configure(path) and target.rig != null, "load fitted Footsie-2"):
			rig = target.rig
			exercise()
	else:
		check("--require-legs" not in OS.get_cmdline_user_args(), "missing required Footsie-2.glb")
	stage.free()
	var ok := Results.write("dance_turn_results.json", {"local_model":installed,
		"checks":checks, "failures":failures, "measures":measures if installed else {}, "show":show})
	quit(0 if ok and failures.is_empty() else 1)

func bone(joint: String) -> Transform3D:
	return rig.global_transform * rig.get_bone_global_pose(rig.find_bone(joint))

func prepare_skin() -> void:
	var body := rig.get_node("Fitted body") as MeshInstance3D
	skin = body.skin
	var arrays := body.mesh.surface_get_arrays(0)
	vertices = arrays[Mesh.ARRAY_VERTEX]
	binds = arrays[Mesh.ARRAY_BONES]
	weights = arrays[Mesh.ARRAY_WEIGHTS]
	# Group by the strongest rest influence, not by world X during a turn.
	for v in vertices.size():
		if vertices[v].y > 0.25:
			continue
		var best := 4 * v
		for k in range(best + 1, best + 4):
			if weights[k] > weights[best]:
				best = k
		var joint := rig.get_bone_name(skin.get_bind_bone(binds[best]))
		var side := 0 if joint.ends_with("_l") else 1
		sole.append(v)
		groups.append(side + (2 if joint.contains("toe_02_") else 0))

func measure_contact(pose: Dictionary, stats: Dictionary) -> void:
	var palette: Array[Transform3D] = []
	for i in skin.get_bind_count():
		palette.append(rig.get_bone_global_pose(skin.get_bind_bone(i)) * skin.get_bind_pose(i))
	var low := PackedFloat32Array([INF, INF, INF, INF])
	var world := rig.global_transform
	for n in sole.size():
		var v := sole[n]
		var p := Vector3.ZERO
		for k in range(4 * v, 4 * v + 4):
			if weights[k] > 0.0:
				p += weights[k] * (palette[binds[k]] * vertices[v])
		low[groups[n]] = minf(low[groups[n]], (world * p).y)
	for i in 2:
		var height: float = pose.left.y if i == 0 else pose.right.y
		var bottom := minf(low[i], low[i + 2])
		var gap := 1000 * (bottom - height)
		stats.sole_min_mm = minf(stats.sole_min_mm, gap)
		stats.sole_max_mm = maxf(stats.sole_max_mm, gap)
		stats.toe_max_mm = maxf(stats.toe_max_mm, 1000 * (low[i + 2] - height))
		if 1000 * bottom < stats.floor_min_mm:
			stats.floor_min_mm = 1000 * bottom
			if pose.has("tick"):
				stats.floor_min_tick = pose.tick
				stats.floor_min_side = "left" if i == 0 else "right"
		if height == 0.0:
			stats.ground_max_mm = maxf(stats.ground_max_mm, 1000 * bottom)
		else:
			stats.lift_max_m = maxf(stats.lift_max_m, bottom)

func sample(pose: Dictionary, stats: Dictionary) -> Vector2:
	target.pose_dance(pose)
	measure_contact(pose, stats)
	stats.samples += 1
	var yaw: float = pose.get("yaw", 0.0)
	var hips := bone("thigh_r").origin - bone("thigh_l").origin
	var right := Vector3.RIGHT.rotated(Vector3.UP, yaw)
	stats.body_deg = maxf(stats.body_deg, rad_to_deg(hips.angle_to(right)))
	stats.knee_gap_m = minf(stats.knee_gap_m,
		bone("calf_l").origin.distance_to(bone("calf_r").origin))
	var angles := Vector2.ZERO
	for side in ["left", "right"]:
		var suffix := "_l" if side == "left" else "_r"
		var goal: Vector3 = target.global_transform * pose[side]
		var ball := bone("ball" + suffix)
		var delta := ball.origin - goal
		var error_mm := 1000 * Vector2(delta.x, delta.z).length()
		if error_mm > stats.ball_mm:
			stats.ball_mm = error_mm
			if pose.has("tick"):
				stats.ball_tick = pose.tick
				stats.ball_side = side
		# The squared forefoot's transverse axis is +X on both fitted feet.
		var heading := right.rotated(Vector3.UP, pose.get(side + "_yaw", 0.0))
		var across := ball.basis.z * Vector3(1, 0, 1)
		stats.forefoot_deg = maxf(stats.forefoot_deg, rad_to_deg(across.angle_to(heading)))
		var hip := bone("thigh" + suffix).origin
		var knee := bone("calf" + suffix).origin
		var ankle := bone("foot" + suffix).origin
		var bend := knee - Geometry3D.get_closest_point_to_segment(knee, hip, ankle)
		var forward := Vector3.FORWARD.rotated(Vector3.UP, yaw)
		stats.knee_forward_m = minf(stats.knee_forward_m, bend.dot(forward))
		var flex := rad_to_deg((knee - hip).angle_to(ankle - knee))
		stats.flex_min_deg = minf(stats.flex_min_deg, flex)
		stats.flex_max_deg = maxf(stats.flex_max_deg, flex)
		angles[0 if side == "left" else 1] = flex
	return angles

func spin(left_support: bool) -> void:
	var pose := STANCE.duplicate()
	var support := "left" if left_support else "right"
	var swing := "right" if left_support else "left"
	var joint := "ball_l" if left_support else "ball_r"
	var pivot: Vector3 = pose[support]
	var offset := Vector3(1.85 if left_support else -1.85, 1.1, 0.85)
	pose[swing] = pivot + offset
	pose.weight = 1.0 if left_support else 0.0
	pose.left_yaw = 0.26
	pose.right_yaw = -0.32
	target.pose_dance(pose)
	var start := target.volumes()
	var planted := bone(joint).origin
	var center := target.global_transform * pivot
	for frame in 97:
		var yaw := (2.0 if left_support else -1.0) * TAU * frame / 96.0
		pose.yaw = yaw
		pose[swing] = pivot + offset.rotated(Vector3.UP, yaw)
		sample(pose, measures)
		measures.pivot_mm = maxf(measures.pivot_mm, 1000 * planted.distance_to(bone(joint).origin))
		var zones := target.volumes()
		if not check(start.size() == 36 and zones.size() == 36, "all 36 turning zones"):
			return
		# With fixed joint angles the entire pose must orbit the planted ball.
		for i in zones.size():
			for key in ["a", "b"]:
				var p: Vector3 = start[i][key] - center
				var expected := center + p.rotated(Vector3.UP, yaw)
				measures.zone_mm = maxf(measures.zone_mm, 1000 * expected.distance_to(zones[i][key]))
			measures.zone_mm = maxf(measures.zone_mm, 1000 * absf(zones[i].radius - start[i].radius))

func turnout() -> void:
	target.pose_dance(STANCE)
	var neutral := target.volumes()
	for frame in 21:
		var t := frame / 20.0
		var pose := STANCE.duplicate()
		pose.yaw = lerpf(-0.6, 0.65, t)
		pose.left_yaw = 0.35 * t
		pose.right_yaw = -0.35 * (1.0 - t)
		sample(pose, measures)
		var zones := target.volumes()
		if not check(zones.size() == 36 and neutral.size() == 36, "turnout zones"):
			return
		# Toe, forefoot, instep and heel capsules pivot independently; shin does not.
		for side in ["left", "right"]:
			var center: Vector3 = target.global_transform * pose[side]
			var angle: float = pose.yaw + pose[side + "_yaw"]
			var first := 0 if side == "left" else 10
			for i in range(first, first + 9):
				for key in ["a", "b"]:
					var p: Vector3 = neutral[i][key] - center
					var expected := center + p.rotated(Vector3.UP, angle)
					measures.foot_mm = maxf(measures.foot_mm, 1000 * expected.distance_to(zones[i][key]))

func crossed_transfer() -> void:
	var yaw := PI * 0.5
	var pose := {"yaw":yaw, "left":Vector3(0.55, 0, -1.35).rotated(Vector3.UP, yaw),
		"right":Vector3(-0.38, 0, 1.35).rotated(Vector3.UP, yaw), "dip":0.0}
	for turn in [-0.35, 0.0, 0.35]:
		pose.left_yaw = turn
		pose.right_yaw = -turn
		for frame in 11:
			var weight := frame / 10.0
			pose.weight = weight
			pose.left_pitch = 25.0 * (1.0 - weight)
			pose.right_pitch = 25.0 * weight
			sample(pose, measures)

func measure_flex_step(stats: Dictionary, tick: int, previous: Vector2, current: Vector2) -> void:
	for i in 2:
		var change := absf(current[i] - previous[i])
		if change > stats.flex_step_deg:
			stats.flex_step_deg = change
			stats.flex_step_tick = tick
			stats.flex_step_side = "left" if i == 0 else "right"
			stats.flex_from_deg = previous[i]
			stats.flex_to_deg = current[i]

func show_cycle() -> void:
	var first_zones: Array[Dictionary]
	var first_flex := Vector2.ZERO
	var previous := Vector2.ZERO
	var pivot := Vector2.ZERO
	var tick := 0
	for move in PHRASES:
		var stats := METRICS.merged({"joint_zone_mm":0.0, "flex_step_deg":0.0})
		show[move] = stats
		for local in DanceShow.LENGTH:
			var pose := DanceShow.sample(tick)
			if not check(pose.move == move and pose.tick == tick and minf(pose.left.y, pose.right.y) == 0.0,
					"show: expected %s with grounded support at %d" % [move, tick]):
				return
			var flex := sample(pose, stats)
			var zones := target.volumes()
			if not check(zones.size() == 36, "show: 36 capsules at %d" % tick):
				return
			for i in 2:
				var suffix := "_l" if i == 0 else "_r"
				var ankle := bone("foot" + suffix).origin
				var knee := bone("calf" + suffix).origin
				var error := maxf(ankle.distance_to(zones[i * 10 + 9].a),
					knee.distance_to(zones[20 + i * 8 + 3].b))
				stats.joint_zone_mm = maxf(stats.joint_zone_mm, 1000 * error)
			if move == "spin":
				# Heel roll changes ball height, not the stage pivot.
				var ball := bone("ball_r").origin
				var point := Vector2(ball.x, ball.z)
				if local == 0:
					pivot = point
					stats.pivot_xz_mm = 0.0
				stats.pivot_xz_mm = maxf(stats.pivot_xz_mm, 1000 * pivot.distance_to(point))
			if tick == 0:
				first_zones = zones
				first_flex = flex
			else:
				measure_flex_step(stats, tick, previous, flex)
			previous = flex
			tick += 1
	show.samples = tick
	# Check the seam without counting the first pose twice.
	target.pose_dance(DanceShow.sample(tick))
	check(target.volumes() == first_zones, "show: exact return to initial capsules")
	measure_flex_step(show.moon, 0, previous, first_flex)

func check_show() -> void:
	for move in PHRASES:
		if not check(show.has(move) and show[move].samples == DanceShow.LENGTH,
				move + ": entire DanceShow phrase on Footsie-2"):
			continue
		var stats: Dictionary = show[move]
		check(stats.floor_min_mm >= 0.0 and stats.ground_max_mm < 1.0,
			move + ": no floor penetration or floating support")
		check(stats.sole_min_mm >= 0.0 and stats.sole_max_mm < 1.0 and stats.toe_max_mm < 1.0,
			move + ": sole and toe pads track contact and lift")
		check(stats.ball_mm < 0.1 and stats.forefoot_deg < 0.01 and stats.body_deg < 0.01,
			move + ": ball targets and independent headings")
		check(stats.knee_forward_m > 0.1 and stats.knee_gap_m > 1.23
			and stats.flex_min_deg > 4.0 and stats.flex_max_deg < 100.0,
			move + ": forward knee flexion and separation")
		check(stats.flex_step_deg < 15.0, move + ": knee flexion step below 15 degrees")
		check(stats.joint_zone_mm < 0.1, move + ": capsules track both ankles and knees")
		if move == "spin":
			check(stats.pivot_xz_mm < 0.1, "spin: right ball stays on the same stage point")

func exercise() -> void:
	prepare_skin()
	var initial := rig.global_transform
	var training := target.volumes()
	target.advance_motion()
	var next := target.volumes()
	target.rewind()
	target.pose_dance(STANCE)
	var zero := target.volumes()
	spin(true)
	spin(false)
	turnout()
	crossed_transfer()
	for key in ["left_yaw", "right_yaw", "yaw"]:
		var pose := STANCE.duplicate()
		pose[key] = -0.35
		sample(pose, measures)
	check(measures.body_deg < 0.01, "hips follow body yaw")
	check(measures.forefoot_deg < 0.01, "forefeet follow body plus independent foot yaw")
	check(measures.ball_mm < 0.1 and measures.pivot_mm < 0.1, "stage goals and planted ball stay fixed")
	check(measures.zone_mm < 0.1, "all world capsules orbit off-center support")
	check(measures.foot_mm < 0.1, "pitched feet turn rigidly about their own balls")
	check(measures.sole_min_mm >= 0.0 and measures.toe_max_mm < 1.0, "skin clears floor and toe pads stay down")
	check(measures.knee_forward_m > 0.1 and measures.knee_gap_m > 1.23
		and measures.flex_min_deg > 4.0 and measures.flex_max_deg < 100.0, "knees bend forward in body frame")
	target.pose_dance(STANCE)
	check(target.volumes() == zero, "omitted yaw fields clear previous turns")
	show_cycle()
	check_show()
	target.pose_dance({"left":STANCE.left, "right":STANCE.right, "left_pitch":0.0, "right_pitch":25.0,
		"weight":0.0, "dip":0.42, "yaw":1.7, "right_yaw":-0.35})
	target.rewind()
	check(target.transform == Transform3D.IDENTITY and rig.global_transform == initial
		and target.volumes() == training, "exact training rewind from a nonzero turn")
	target.advance_motion()
	check(target.volumes() == next, "training clock and heading fully restored")
