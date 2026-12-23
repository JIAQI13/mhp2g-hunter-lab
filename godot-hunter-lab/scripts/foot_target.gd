extends Node3D

# One static GLB in metres, mirrored about the training lane. Capsule coordinates
# are in the same left-foot atlas frame as build_foot_target.py, in millimetres.
const SIZE := 13.0
const PARTS := [
	[Vector3(-21, 12, 135), Vector3(-21, 12, 168), 12],
	[Vector3(-1, 11, 132), Vector3(1, 10, 167), 10],
	[Vector3(15, 10, 130), Vector3(16, 8, 158), 9],
	[Vector3(29, 9, 121), Vector3(31, 8, 146), 8],
	[Vector3(41, 9, 115), Vector3(43, 7, 136), 7],
	[Vector3(-18, 19, 117), Vector3(32, 18, 106), 20],
	[Vector3(-12, 24, 89), Vector3(22, 22, 82), 23],
	[Vector3(5, 30, 67), Vector3(2, 45, 20), 29],
	[Vector3(2, 27, -19), Vector3(2, 36, 5), 27],
	[Vector3(1, 47, -2), Vector3(1, 105, -2), 28],
]

var flashing := false
var _shell := ShaderMaterial.new()
var _materials: Array[StandardMaterial3D] = []

func configure(path: String) -> bool:
	if path.is_empty():
		path = OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character/foot-target.glb")
	if not FileAccess.file_exists(path) or path.get_extension().to_lower() != "glb":
		return false
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		return false
	var source := doc.generate_scene(state) as Node3D
	if not source:
		return false
	var shell := source.get_node_or_null("FootShell") as MeshInstance3D
	if not shell or not shell.mesh or not _valid_bounds(shell.transform * shell.get_aabb()):
		source.free()
		return false
	_shell.shader = preload("res://scripts/foot_target.gdshader")
	for side in [-1, 1]:
		var foot := Node3D.new()
		foot.name = "Left" if side < 0 else "Right"
		foot.transform = Transform3D(Basis.from_scale(Vector3(side, 1, -1) * SIZE),
			Vector3(0.55 * side, 0, 0.65))
		add_child(foot)
		for part in source.get_children():
			if not part is MeshInstance3D or not part.mesh:
				continue
			var instance := MeshInstance3D.new()
			instance.name = part.name
			instance.mesh = part.mesh
			instance.transform = part.transform
			foot.add_child(instance)
			if part == shell:
				instance.material_override = _shell
				continue
			var base: Material = part.mesh.surface_get_material(0)
			var mat: StandardMaterial3D = base.duplicate() if base is StandardMaterial3D else StandardMaterial3D.new()
			instance.material_override = mat
			_materials.append(mat)
	source.free()
	return true

static func _valid_bounds(box: AABB) -> bool:
	return box.position.distance_to(Vector3(-0.04, 0, -0.049)) < 0.01 \
		and box.end.distance_to(Vector3(0.052, 0.132, 0.18)) < 0.015

func volumes() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for foot in get_children():
		for part in PARTS:
			result.append({"kind":"capsule", "a":foot.global_transform * (part[0] * 0.001),
				"b":foot.global_transform * (part[1] * 0.001), "radius":part[2] * SIZE * 0.001})
	return result

func set_hit_flash(active: bool) -> void:
	if flashing == active:
		return
	flashing = active
	_shell.set_shader_parameter("hit", active)
	for mat in _materials:
		mat.emission_enabled = active
		mat.emission = Color("ff7850")
		mat.emission_energy_multiplier = 0.7
