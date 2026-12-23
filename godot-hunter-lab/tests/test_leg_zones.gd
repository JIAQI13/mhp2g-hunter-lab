extends SceneTree

const Zones = preload("res://scripts/leg_zones.gd")
const Events = preload("res://scripts/attack_events.gd")
const Results = preload("res://tests/results_writer.gd")
const TOES := ["bigtoe", "indextoe", "middletoe", "ringtoe", "littletoe"]
const SIDES := ["_l", "_r"]

var checks := 0
var failures: Array[String] = []
var nails := {}
var zones := Zones.new()
var rig: Skeleton3D

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)

func invalid_skeletons() -> void:
	check(not zones.bind(null) and zones.volumes().is_empty(), "unbound")
	var invalid := Skeleton3D.new()
	check(not zones.bind(invalid) and zones.volumes().is_empty(), "empty skeleton")
	invalid.add_bone("thigh_l")
	check(not zones.bind(invalid) and zones.volumes().is_empty(), "missing calf")
	for bone in ["calf_l", "foot_l", "ball_l"]:
		invalid.add_bone(bone)
	check(not zones.bind(invalid) and zones.volumes().is_empty(), "disconnected bones")
	invalid.free()

func rig_path() -> String:
	return OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character/Footsie-2.glb")

func run() -> void:
	invalid_skeletons()
	var path := rig_path()
	var installed := FileAccess.file_exists(path)
	if not installed:
		check("--require-legs" not in OS.get_cmdline_user_args(), "missing required Footsie-2.glb")
	else:
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		state.handle_binary_image = GLTFState.HANDLE_BINARY_DISCARD_TEXTURES
		var loaded := doc.append_from_file(path, state) == OK
		check(loaded, "load private rig")
		if loaded:
			var source := doc.generate_scene(state) as Node3D
			check(source != null, "generate scene")
			if source:
				rig = source.get_node_or_null("Footsie-2/Skeleton/Skeleton3D") as Skeleton3D
				var bound := rig != null and zones.bind(rig)
				check(bound and zones.volumes().is_empty(), "bind off tree")
				if bound:
					exercise(source)
				source.free()
				check(zones.volumes().is_empty(), "freed rig")
	var ok := Results.write("leg_zones_results.json", {"installed":installed, "checks":checks, "failures":failures})
	quit(0 if ok and failures.is_empty() else 1)

func exercise(source: Node3D) -> void:
	# Independent landmark: bounds of the enamel vertices in rest space.
	var anchor := Vector3.ZERO
	for suffix in SIDES:
		for toe in TOES:
			var bone: String = toe + "_02" + suffix
			var plate := rig.get_node(bone).get_child(0) as MeshInstance3D
			var rest := rig.get_bone_global_rest(rig.find_bone(bone))
			var frame := rest * plate.transform
			var vertices: PackedVector3Array = plate.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var box := AABB(frame * vertices[0], Vector3.ZERO)
			for vertex in vertices:
				box = box.expand(frame * vertex)
			nails[bone] = rest.affine_inverse() * box.get_center()
			if toe == "bigtoe":
				anchor += box.get_center() * 0.5
	# Never put any source geometry in the scene tree.
	for child in rig.get_children():
		child.free()
	anchor.y = 0
	var facing := Basis(Vector3.UP, PI + 0.20)
	source.transform = Transform3D(facing, Vector3(0, 0, -0.142) - facing * anchor).scaled(Vector3.ONE * 11)
	root.add_child(source)
	var initial := zones.volumes()
	check(initial.size() == 36, "twenty foot and sixteen leg capsules")
	if initial.size() != 36:
		return
	coverage(initial, "rest")
	check(not touches(initial, Vector3(0, 1.5, 0.8)), "no old training target")
	var old_heel: Vector3 = initial[8].a
	for bone in ["thigh_l", "calf_l", "foot_l", "bigtoe_02_r"]:
		var index := rig.find_bone(bone)
		var turn := Quaternion(Vector3.BACK, -0.42 if bone == "calf_l" else 0.55)
		rig.set_bone_pose_rotation(index, rig.get_bone_pose_rotation(index) * turn)
	var moved := zones.volumes()
	coverage(moved, "posed")
	check(not touches(moved, old_heel) and initial[8].a == old_heel, "no stale heel or mutated snapshot")
	check(moved[10].a == initial[10].a and moved[10].b.distance_to(initial[10].b) > 0.08,
		"distal joint moves just the toe tip")
	var change := Transform3D(Basis(Vector3.RIGHT, 0.5).scaled(Vector3.ONE * 0.5), Vector3(2, 4, -3))
	source.transform = change * source.transform
	var transformed := zones.volumes()
	for i in moved.size():
		check(transformed[i].a.distance_to(change * moved[i].a) < 0.0001
			and transformed[i].b.distance_to(change * moved[i].b) < 0.0001
			and is_equal_approx(transformed[i].radius, moved[i].radius * 0.5), "world transform %d" % i)
	var empty := Skeleton3D.new()
	check(not zones.bind(empty) and zones.volumes().is_empty(), "failed rebind clears old volumes")
	empty.free()
	check(zones.bind(rig), "rebind in tree")

func pose(bone: String) -> Transform3D:
	return rig.global_transform * rig.get_bone_global_pose(rig.find_bone(bone))

func touches(volumes: Array, point: Vector3) -> bool:
	var probe := {"kind":"sphere", "a":point, "radius":0.01}
	for volume in volumes:
		if Events.volumes_intersect(volume, probe):
			return true
	return false

func coverage(volumes: Array[Dictionary], label: String) -> void:
	for i in volumes.size():
		var v := volumes[i]
		check(not Events.read_volume(v).is_empty() and v.kind == "capsule" and v.radius > 0
			and v.a != v.b, "%s valid capsule %d" % [label, i])
	for side in SIDES.size():
		var suffix: String = SIDES[side]
		var start := side * 10
		for i in TOES.size():
			var bone: String = TOES[i] + "_02" + suffix
			check(touches([volumes[start + i]], pose(bone) * nails[bone]), label + " nail " + bone)
		var foot := pose("foot" + suffix)
		var knee := pose("calf" + suffix).origin
		var hip := pose("thigh" + suffix).origin
		var ball := pose("ball" + suffix).origin
		var down := foot.basis.x.normalized() * (-1 if side == 0 else 1)
		var heel := foot.origin + (down * 0.5 - foot.origin.direction_to(ball) * 0.2) * foot.origin.distance_to(ball)
		check(touches([volumes[start + 5]], ball), label + " ball" + suffix)
		check(touches([volumes[start + 6]], ball.lerp(foot.origin, 0.25)), label + " forefoot" + suffix)
		check(touches([volumes[start + 7]], ball.lerp(foot.origin, 0.75)), label + " instep" + suffix)
		check(touches([volumes[start + 8]], heel), label + " heel" + suffix)
		check(touches([volumes[start + 9]], foot.origin), label + " ankle" + suffix)
		for i in 11:
			var t := i * 0.1
			check(touches(volumes, foot.origin.lerp(knee, t)), "%s calf%s %d" % [label, suffix, i])
			check(touches(volumes, knee.lerp(hip, t)), "%s thigh%s %d" % [label, suffix, i])
		check(not touches(volumes, knee + Vector3.BACK * 2.5), label + " clear past knee" + suffix)
	var gap := pose("foot_l").origin.lerp(pose("foot_r").origin, 0.5)
	check(not touches(volumes, gap), label + " no bridge between ankles")
