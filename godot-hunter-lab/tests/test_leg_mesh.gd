extends SceneTree

const Legs := preload("res://scripts/leg_mesh.gd")
const Results := preload("res://tests/results_writer.gd")

var checks := 0
var failures: Array[String] = []
var report := {"failures": failures}

func _model_path() -> String:
	return OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character/Footsie-2.glb")

func _initialize() -> void:
	_check(Legs.prepare(null) == null, "reject null")
	var empty := Node3D.new()
	_check(Legs.prepare(empty) == null, "reject unrelated scene")
	empty.free()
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
	elif "--require-legs" in OS.get_cmdline_user_args():
		_check(false, "missing required Footsie-2.glb")
	report.checks = checks
	var written := Results.write("leg_mesh_results.json", report)
	quit(0 if written and failures.is_empty() else 1)

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok and not failures.has(label):
		failures.append(label)
	return ok

func _inspect(source: Node3D) -> void:
	var body := source.find_child("Fitted body", true, false) as MeshInstance3D
	if not _check(body != null, "missing body"):
		return
	var rig := body.get_parent() as Skeleton3D
	var original := body.mesh
	var skin := body.skin
	var mat := body.get_active_material(0) as StandardMaterial3D
	var transforms := [source.transform, rig.transform, body.transform]
	var bones := []
	for i in rig.get_bone_count():
		bones.append([rig.get_bone_rest(i), rig.get_bone_pose(i)])
	var nails := source.find_children("*toe nail", "MeshInstance3D", true, false)
	var nail_materials := []
	for nail in nails:
		nail_materials.append([nail.get_active_material(0), nail.get_active_material(1)])
	var extra := MeshInstance3D.new()
	source.add_child(extra)
	_check(Legs.prepare(source) == null and body.mesh == original and rig.has_node("head"),
		"unexpected geometry must fail without mutation")
	extra.free()
	var start := Time.get_ticks_usec()
	var prepared := Legs.prepare(source)
	report.preparation_ms = (Time.get_ticks_usec() - start) / 1000.0
	if not _check(prepared == rig and prepared != null and body.mesh.get_surface_count() == 2,
			"expected same skeleton and two body surfaces"):
		return
	_check(not source.is_inside_tree() and transforms == [source.transform, rig.transform, body.transform],
		"detached and unchanged transforms")
	_check(body.skin == skin and rig.get_bone_count() == bones.size(), "skin and bone count")
	for i in rig.get_bone_count():
		_check(bones[i] == [rig.get_bone_rest(i), rig.get_bone_pose(i)], "rig rest or pose changed")
	_check(nails.size() == 10 and source.find_children("*", "MeshInstance3D", true, false).size() == 11,
		"only nails and fitted legs remain")
	for i in nails.size():
		var nail := nails[i] as MeshInstance3D
		if _check(is_instance_valid(nail) and nail.get_parent() is BoneAttachment3D, "lost nail attachment"):
			_check(nail_materials[i] == [nail.get_active_material(0), nail.get_active_material(1)], "nail material changed")
	_check(mat != null and body.get_active_material(0) == mat and body.mesh.surface_get_material(0) == mat,
		"legs and feet must share the original skin material")
	var suit := body.get_active_material(1) as ShaderMaterial
	_check(suit and suit.shader and not "ALPHA" in suit.shader.code and not "discard" in suit.shader.code,
		"opaque swim fabric")
	var bare := body.mesh.surface_get_arrays(0)
	var cloth := body.mesh.surface_get_arrays(1)
	_compare_feet(original.surface_get_arrays(0), bare)
	var pelvis := rig.get_bone_global_rest(rig.find_bone("pelvis")).affine_inverse()
	var spine := rig.get_bone_global_rest(rig.find_bone("spine_02"))
	var waist := Plane(spine.basis.x.normalized(), spine.origin + spine.basis.x * 0.045)
	_check_coverage(bare, cloth, pelvis, waist)
	_check_closed([bare, cloth], pelvis)
	_check(Legs.prepare(source) == null, "do not cut an already prepared mesh")

func _compare_feet(before: Array, feet: Array) -> void:
	var vertices := {}
	for i in feet[Mesh.ARRAY_VERTEX].size():
		var p: Vector3 = feet[Mesh.ARRAY_VERTEX][i]
		vertices[[p, feet[Mesh.ARRAY_TEX_UV][i]]] = i
	var count := 0
	for i in before[Mesh.ARRAY_VERTEX].size():
		var p: Vector3 = before[Mesh.ARRAY_VERTEX][i]
		if p.y > 0.2:
			continue
		count += 1
		var j: int = vertices.get([p, before[Mesh.ARRAY_TEX_UV][i]], -1)
		if not _check(j >= 0, "foot position or UV changed"):
			return
		for channel in [Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
			_check(before[channel].slice(4*i, 4*i+4) == feet[channel].slice(4*j, 4*j+4), "foot binding changed")
		_check(before[Mesh.ARRAY_TEX_UV2][i] == feet[Mesh.ARRAY_TEX_UV2][j], "secondary UV changed")
	report.original_foot_vertices = count

# Bound whole triangles, not just points. The forward thigh overlaps the
# pelvis in the imported pose, so also bound the interpolated trunk weight.
func _check_coverage(bare: Array, cloth: Array, pelvis: Transform3D, waist: Plane) -> void:
	var points: PackedVector3Array = pelvis * bare[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = bare[Mesh.ARRAY_INDEX]
	var trunk := PackedFloat32Array()
	var band := INF
	for i in points.size():
		band = minf(band, -waist.distance_to(bare[Mesh.ARRAY_VERTEX][i]))
		var w := 0.0
		for j in range(i * 4, i * 4 + 4):
			if bare[Mesh.ARRAY_BONES][j] < 10:
				w += bare[Mesh.ARRAY_WEIGHTS][j]
		trunk.append(w)
	report.min_band_m = band
	_check(band >= 0.029 and band <= 0.031, "continuous waist band above both leg openings")
	var exposed := 0
	for i in range(0, idx.size(), 3):
		var a := idx[i]
		var b := idx[i+1]
		var c := idx[i+2]
		var hi := points[a].max(points[b]).max(points[c])
		var lo := points[a].min(points[b]).min(points[c])
		var weight := maxf(trunk[a], maxf(trunk[b], trunk[c]))
		if hi.x < -0.130 or weight < 0.36:
			continue
		var lateral := maxf(lo.z, -hi.z)
		if lateral < 0.012 or (lo.y < -0.080 and lateral < 0.039) or (lo.y < 0.045 and lateral < 0.021):
			exposed += 1
	report.exposed_triangles = exposed
	_check(exposed == 0, "bare triangle in protected panel")
	var bottom := 1.0
	var cap := 0
	for p: Vector3 in cloth[Mesh.ARRAY_VERTEX]:
		var q := pelvis * p
		bottom = minf(bottom, q.x)
		if q.x > 0.13 and absf(q.y) < 0.03 and absf(q.z) < 0.03:
			cap += 1
	_check(bottom < -0.115 and bottom > -0.145, "suit must cover the gusset but not the legs")
	_check(cap == 1, "closed waist cap center")

func _check_closed(surfaces: Array, pelvis: Transform3D) -> void:
	# Weld across UV/material splits by position. Coincident vertices must
	# also deform identically; each directed edge needs one reverse edge.
	var welded := {}
	var bindings := {}
	var edges := {}
	var seam := {}
	var positions_by_id := PackedVector3Array()
	var top := 0.0
	for s in surfaces.size():
		var surface: Array = surfaces[s]
		var ids := PackedInt32Array()
		var positions: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
		var idx: PackedInt32Array = surface[Mesh.ARRAY_INDEX]
		for i in positions.size():
			var p := positions[i]
			top = maxf(top, p.y)
			var bones: PackedInt32Array = surface[Mesh.ARRAY_BONES].slice(i*4, i*4+4)
			var weights: PackedFloat32Array = surface[Mesh.ARRAY_WEIGHTS].slice(i*4, i*4+4)
			var sum := 0.0
			for k in 4:
				sum += weights[k]
				_check(weights[k] == 0 or bones[k] < 10 or bones[k] >= 276, "arm influence")
			_check(p.is_finite() and absf(sum - 1.0) < 0.001, "invalid vertex or weights")
			if not welded.has(p):
				positions_by_id.append(pelvis * p)
			ids.append(welded.get_or_add(p, welded.size()))
			_check(bindings.get_or_add(p, [bones, weights]) == [bones, weights], "split seam in motion")
		for t in range(0, idx.size(), 3):
			for j in 3:
				var e := Vector2i(ids[idx[t+j]], ids[idx[t+(j+1)%3]])
				_check(not edges.has(e), "duplicate or inverted triangle")
				edges[e] = s
	var open := 0
	for e in edges:
		if not edges.has(Vector2i(e.y, e.x)):
			open += 1
		elif edges[e] == 0 and edges[Vector2i(e.y, e.x)] == 1:
			_check(not seam.has(e.x), "branched leg opening")
			seam[e.x] = e.y
	report.open_edges = open
	report.triangles = edges.size() / 3
	report.top_m = top
	_check(open == 0, "open cut")
	_check(top > 1.0 and top < 1.1, "waist height")
	_check_openings(seam, positions_by_id)

func _check_openings(seam: Dictionary, points: PackedVector3Array) -> void:
	var widths := Vector2.ZERO
	var loops := 0
	var sides := 0
	while not seam.is_empty():
		var start: int = seam.keys()[0]
		var i := start
		var high := -1.0
		var cuts := Vector2i.ZERO
		var side := 0
		while seam.has(i):
			var p := points[i]
			var next: int = seam[i]
			seam.erase(i)
			i = next
			var q := points[i]
			if absf(p.z) > 0.13:
				high = maxf(high, p.x)
				side |= 1 if p.z > 0 else 2
			if (p.x < 0) != (q.x < 0):
				var cut := p.lerp(q, -p.x / (q.x - p.x))
				var panel := int(cut.y > 0)
				widths[panel] += absf(cut.z)
				cuts[panel] += 1
		_check(i == start and high > 0.075 and cuts == Vector2i.ONE and side != 3,
			"closed high-cut leg opening with one front and one back edge")
		sides |= side
		loops += 1
	report.leg_openings = loops
	report.front_width_m = widths.x
	report.back_width_m = widths.y
	_check(loops == 2 and sides == 3, "one leg opening per side")
	_check(widths.x > 0.11 and widths.x < 0.19 and widths.y > 0.028 and widths.y < 0.055,
		"wide front and narrow back at pelvis height")
