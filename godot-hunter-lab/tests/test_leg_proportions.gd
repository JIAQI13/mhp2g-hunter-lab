extends SceneTree

const Target := preload("res://scripts/foot_target.gd")
const Results := preload("res://tests/results_writer.gd")

var failures: Array[String] = []
var checks := 0
var measures := {}
var points := PackedVector3Array()
var faces := PackedInt32Array()

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures.append(label)
	return ok

func _run() -> void:
	var path := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character/Footsie-2.glb")
	var installed := FileAccess.file_exists(path)
	if installed:
		var target := Target.new()
		if _check(target.configure(path) and target.rig != null, "load moving target"):
			root.add_child(target)
			_inspect(target.rig)
			_zones(target)
		target.free()
	else:
		_check("--require-legs" not in OS.get_cmdline_user_args(), "missing required Footsie-2.glb")
	var written := Results.write("leg_proportions_results.json", {
		"installed":installed, "checks":checks, "failures":failures, "measures":measures})
	quit(0 if written and failures.is_empty() else 1)

func _range(label: String, value: float, low: float, high: float) -> void:
	measures[label] = value
	_check(low <= value and value <= high, "%s %.3f outside [%.2f, %.2f]" % [label, value, low, high])

func _zones(target: Target) -> void:
	var zones := target.volumes()
	if not _check(zones.size() == 36, "all fitted zones"):
		return
	var cm := 100.0 / target.rig.global_transform.basis.x.length()
	for side in [0, 1]:
		var start: int = 20 + side * 8
		_range("calf_radius_cm_%d" % side, zones[start + 2].radius * cm, 5.0, 5.7)
		_range("knee_radius_cm_%d" % side, zones[start + 4].radius * cm, 5.2, 5.9)
		_range("thigh_radius_cm_%d" % side, zones[start + 6].radius * cm, 8.0, 8.8)

# Measure the displayed, weighted mesh in skeleton centimetres before giant scaling.
func _inspect(rig: Skeleton3D) -> void:
	var body := rig.get_node("Fitted body") as MeshInstance3D
	var palette: Array[Transform3D] = []
	for i in body.skin.get_bind_count():
		palette.append(rig.get_bone_global_pose(body.skin.get_bind_bone(i)) * body.skin.get_bind_pose(i))
	var center := rig.get_bone_global_pose(rig.find_bone("pelvis")).origin.x
	var floor_y := INF
	var hem := INF
	var top := -INF
	var rim := PackedVector2Array()
	var rim_low := INF
	for surface in 2:
		var arrays := body.mesh.surface_get_arrays(surface)
		var p: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var offset := points.size()
		for index in arrays[Mesh.ARRAY_INDEX]:
			faces.append(index + offset)
		for i in p.size():
			var v := Vector3.ZERO
			for j in range(i * 4, i * 4 + 4):
				v += weights[j] * (palette[bones[j]] * p[i])
			v.x -= center
			v *= 100.0
			floor_y = minf(floor_y, v.y)
			if surface == 1:
				hem = minf(hem, v.y)
				top = maxf(top, v.y)
				if arrays[Mesh.ARRAY_TEX_UV2][i].x < 0.00001:
					rim.append(Vector2(v.x, v.z))
					rim_low = minf(rim_low, v.y)
			points.append(v)
	_range("sole_cm", floor_y, 0.0, 0.1)
	_range("waist_height_cm", top, 105.0, 108.0)
	_range("garment_bottom_cm", hem, 82.0, 86.0)
	_range("rim_tilt_cm", top - rim_low, 0.0, 0.7)
	var waist := _perimeter(rim)
	var hips := 0.0
	for h in range(84, 100):
		hips = maxf(hips, _tape(h))
	_range("waist_cm", waist, 63.0, 66.0)
	_range("hips_cm", hips, 91.0, 95.0)
	_range("waist_hip_ratio", waist / hips, 0.69, 0.70)
	for side in [1, -1]:
		var suffix := "_l" if side == 1 else "_r"
		var knee := rig.get_bone_global_pose(rig.find_bone("calf" + suffix)).origin.y * 100.0
		_range("knee_height_cm" + suffix, knee, 49.0, 51.0)
		_range("knee_cm" + suffix, _tape(knee, side), 33.0, 35.0)
		var ankle := INF
		for h in range(10, 17):
			ankle = minf(ankle, _tape(h, side))
		_range("ankle_cm" + suffix, ankle, 20.0, 21.0)
		var calf := 0.0
		var peak := 0
		for h in range(21, floori(knee) - 3):
			var girth := _tape(h, side)
			if girth > calf:
				peak = h
				calf = girth
		_range("calf_cm" + suffix, calf, 32.0, 34.0)
		_range("calf_peak_height_cm" + suffix, peak, 36.0, 41.0)
		_range("shin_at_23_cm" + suffix, _tape(23.0, side), 22.0, 26.0)
		var thigh := 0.0
		for h in range(60, floori(hem)):
			thigh = maxf(thigh, _tape(h, side))
		_range("thigh_cm" + suffix, thigh, 51.0, 54.0)

# One upward edge per straddling triangle. The hull acts like a taut tape,
# bridging folds and the space between the legs only for the hip measurement.
func _tape(height: float, side := 0) -> float:
	var hits := PackedVector2Array()
	for i in range(0, faces.size(), 3):
		var a := points[faces[i]]
		var b := points[faces[i+1]]
		var c := points[faces[i+2]]
		if (a.y < height) == (b.y < height) and (b.y < height) == (c.y < height):
			continue
		for j in 3:
			var p := points[faces[i+j]]
			var q := points[faces[i+(j+1)%3]]
			if p.y < height and q.y >= height:
				var v := p.lerp(q, (height - p.y) / (q.y - p.y))
				if side * v.x >= 0:
					hits.append(Vector2(v.x, v.z))
	return _perimeter(hits)

func _perimeter(hits: PackedVector2Array) -> float:
	if hits.size() < 3:
		return 0.0
	var hull := Geometry2D.convex_hull(hits)
	var length := 0.0
	for i in range(1, hull.size()):
		length += hull[i].distance_to(hull[i-1])
	return length
