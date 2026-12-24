extends SceneTree

const Anklets := preload("res://scripts/leg_anklets.gd")
const Legs := preload("res://scripts/leg_mesh.gd")
const Motion := preload("res://scripts/leg_motion.gd")
const Target := preload("res://scripts/foot_target.gd")
const Results := preload("res://tests/results_writer.gd")

var checks := 0
var failures: Array[String] = []
var report := {"failures": failures}

func _model_path() -> String:
	return OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character/Footsie-2.glb")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await _synthetic()
	var path := _model_path()
	report.installed = FileAccess.file_exists(path)
	if report.installed:
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		if _check(doc.append_from_file(path, state) == OK, "load local Footsie-2.glb"):
			var source := doc.generate_scene(state) as Node3D
			if _check(source != null, "generate_scene"):
				_inspect(source)
				source.free()
		var target := Target.new()
		if _check(target.configure(path) and target.rig != null, "load fitted training rig"):
			_fit_poses(target.rig, target._motion, "fitted_")
		target.free()
	elif "--require-legs" in OS.get_cmdline_user_args():
		_check(false, "missing required Footsie-2.glb")
	report.checks = checks
	var written := Results.write("leg_anklets_results.json", report)
	quit(0 if written and failures.is_empty() else 1)

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok and not failures.has(label):
		failures.append(label)
	return ok

# Exercise the real fitting code with two different radii even without a GLB.
func _synthetic() -> void:
	_check(not Anklets.attach(null), "reject null")
	var rig := Skeleton3D.new()
	_check(not Anklets.attach(rig), "reject empty skeleton")
	var body := MeshInstance3D.new()
	body.name = "Fitted body"
	rig.add_child(body)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in ["l", "r"]:
		var calf := rig.add_bone("calf_" + side)
		var foot := rig.add_bone("foot_" + side)
		var x := 0.12 if side == "l" else -0.12
		rig.set_bone_parent(foot, calf)
		rig.set_bone_rest(calf, Transform3D(Basis.IDENTITY, Vector3(x, 0.4, 0)))
		rig.set_bone_rest(foot, Transform3D(Basis.IDENTITY, Vector3.DOWN * 0.4))
		if side == "r":
			_check(not Anklets.attach(rig) and rig.get_child_count() == 1, "missing right skin")
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.035 if side == "l" else 0.045
		cylinder.bottom_radius = cylinder.top_radius
		cylinder.height = 0.2
		st.append_from(cylinder, 0, Transform3D(Basis.IDENTITY, Vector3(x, 0, 0)))
		body.mesh = st.commit()
		st.commit(body.mesh)
		_check(not Anklets.attach(rig), "reject mesh without swim fabric shader")
		var knit := ShaderMaterial.new()
		knit.shader = preload("res://scripts/leg_mesh.gdshader")
		body.mesh.surface_set_material(1, knit)
		if side == "l":
			_check(not Anklets.attach(rig) and rig.get_child_count() == 1, "no partial attachment")
	rig.reset_bone_poses()
	if _check(Anklets.attach(rig), "attach to test cylinders"):
		_check(not Anklets.attach(rig) and rig.get_child_count() == 3, "reject duplicate")
		var rings := _parts(rig)
		for side in rings:
			var radius := 0.035 if side == "l" else 0.045
			for i in 16:
				var p: Vector3 = rings[side][i]
				_check(absf(Vector2(p.x, p.z).length() - radius - 0.0044) < 0.0003,
						"ring follows synthetic skin " + side)
		# Only the synthetic rig enters the tree. Check actual socket updates
		# under a scaled parent rather than manually assigning the socket pose.
		rig.scale = Vector3.ONE * 11
		root.add_child(rig)
		rig.set_bone_pose_rotation(0, Quaternion(Vector3.RIGHT, 0.4))
		await process_frame
		await process_frame
		for side in rings:
			var socket := rig.get_node("Anklet_" + side) as BoneAttachment3D
			var pose := rig.get_bone_global_pose(rig.find_bone("calf_" + side))
			_check(socket.global_transform.is_equal_approx(rig.global_transform * pose), "follow calf " + side)
	rig.free()

# Recover centers from the actual merged meshes, not a second fit.
func _parts(rig: Skeleton3D) -> Dictionary:
	var rings := {}
	for side in ["l", "r"]:
		var socket := rig.get_node_or_null("Anklet_" + side) as BoneAttachment3D
		if not _check(socket and socket.bone_name == "calf_" + side and not socket.override_pose \
				and socket.get_child_count() == 2, "calf socket " + side):
			continue
		var parts := {}
		for label in ["Pearls", "Chain"]:
			var part := socket.get_node_or_null(label) as MeshInstance3D
			if not _check(part and part.get_meta("study_material", "") == label and part.mesh is ArrayMesh \
					and part.mesh.get_surface_count() == 1 and part.transform == Transform3D.IDENTITY,
					"merged " + label):
				continue
			var mat := part.mesh.surface_get_material(0) as StandardMaterial3D
			_check(mat and is_equal_approx(mat.roughness, 0.21 if label == "Pearls" else 0.29) \
					and mat.albedo_color.r > mat.albedo_color.b, "studio base material " + label)
			parts[label] = part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		if parts.size() != 2:
			continue
		var beads: PackedVector3Array = parts.Pearls
		var wire: PackedVector3Array = parts.Chain
		if not _check(beads.size() >= 17 and beads.size() % 17 == 0 and wire.size() == 98 * 8,
				"16 pearls, pendant, loop and stem"):
			continue
		var centers := PackedVector3Array()
		var stride := beads.size() / 17
		for i in 17:
			var bounds := AABB(beads[i * stride], Vector3.ZERO)
			for j in stride:
				bounds = bounds.expand(beads[i * stride + j])
			_check(bounds.size.is_equal_approx(Vector3.ONE * 0.0088), "pearl diameter")
			centers.append(bounds.get_center())
		for i in 98:
			if i < 96 and i % 6 != 0:
				continue
			var center := centers[i / 6] if i < 96 else centers[0 if i == 96 else 16]
			for j in 8:
				var r := wire[i * 8 + j].distance_to(center)
				_check(absf(r - (0.00085 if i < 96 else 0.0008)) < 0.00001, "wire crosses pearls")
		var rest := rig.get_bone_global_rest(rig.find_bone("calf_" + side))
		var drop := rest.basis * (centers[-1] - centers[0])
		_check(drop.y < -0.035 and drop.x * (1 if side == "l" else -1) > 0.0, "outside drop " + side)
		rings[side] = centers
	return rings

func _inspect(source: Node3D) -> void:
	var rig := Legs.prepare(source)
	if not _check(rig != null, "prepare legs"):
		return
	var body := rig.get_node("Fitted body") as MeshInstance3D
	var mesh := body.mesh
	var count := rig.get_child_count()
	if not _check(Anklets.attach(rig), "attach to prepared legs"):
		return
	_check(not rig.is_inside_tree() and body.mesh == mesh and rig.get_child_count() == count + 2,
			"only two new sockets, still detached")
	var motion := Motion.new()
	if _check(motion.bind(rig), "bind motion with both anklets"):
		_fit_poses(rig, motion, "")

func _fit_poses(rig: Skeleton3D, motion: Motion, prefix: String) -> void:
	var rings := _parts(rig)
	if not _check(rings.size() == 2, prefix + "both anklets"):
		return
	var body := rig.get_node("Fitted body") as MeshInstance3D
	var skin := body.mesh.surface_get_arrays(0)
	for clip in ["FootStand", "FootRaise", "FootShift"]:
		motion.sample(clip, 1.0 if clip == "FootShift" else 2.0)
		var posed := _skin(rig, body.skin, skin)
		for side in rings:
			var calf := rig.get_bone_global_pose(rig.find_bone("calf_" + side))
			var ankle := rig.get_bone_global_pose(rig.find_bone("foot_" + side)).origin
			var centers: PackedVector3Array = rings[side]
			_fit(prefix + clip + "_" + side, calf * centers, calf.origin - ankle, posed, skin[Mesh.ARRAY_INDEX])

func _skin(rig: Skeleton3D, skin: Skin, arrays: Array) -> PackedVector3Array:
	var palette: Array[Transform3D] = []
	for i in skin.get_bind_count():
		palette.append(rig.get_bone_global_pose(skin.get_bind_bone(i)) * skin.get_bind_pose(i))
	var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var posed := PackedVector3Array()
	for i in p.size():
		var point := Vector3.ZERO
		for k in range(4 * i, 4 * i + 4):
			point += weights[k] * (palette[bones[k]] * p[i])
		posed.append(point)
	return posed

func _fit(label: String, beads: PackedVector3Array, up: Vector3,
		skin: PackedVector3Array, indices: PackedInt32Array) -> void:
	var center := (beads[0] + beads[8]) * 0.5
	var nearby := PackedInt32Array()
	for j in range(0, indices.size(), 3):
		if skin[indices[j]].distance_squared_to(center) < 0.08 * 0.08:
			nearby.append(j)
	var low := INF
	var high := -INF
	for i in beads.size():
		var origin := center
		if i == 16:
			origin += (beads[i] - center).project(up)
		var ray := origin.direction_to(beads[i])
		var radius := INF
		for j in nearby:
			var hit = Geometry3D.ray_intersects_triangle(origin, ray,
					skin[indices[j]], skin[indices[j + 1]], skin[indices[j + 2]])
			if hit != null:
				radius = minf(radius, origin.distance_to(hit))
		var gap := (beads[i].distance_to(origin) - radius) * 1000.0
		if i == 16:
			_check(gap > 4.4 and gap < 25.0, "pendant clear of skin " + label)
			report[label + "_pendant_mm"] = gap
			continue
		low = minf(low, gap)
		high = maxf(high, gap)
	report[label + "_ring_mm"] = [low, high]
	_check(low > 2.0 and high < 7.0, "pearl center to posed skin (mm) " + label)
