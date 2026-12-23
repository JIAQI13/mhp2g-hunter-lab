extends Node3D

const STUDY_SIZE := 11.0
const SIDES := ["Left", "Right"]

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
var _zones: Array[Transform3D] = []
var _overlay := StandardMaterial3D.new()
var _shell := ShaderMaterial.new()
var _materials: Array[StandardMaterial3D] = []

func configure(path: String) -> bool:
	if not path.is_empty():
		return _load_glb(path)
	var folder := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character")
	return _load_glb(folder.path_join("foot-study.glb")) or _load_glb(folder.path_join("foot-target.glb"))

func _load_glb(path: String) -> bool:
	if not FileAccess.file_exists(path) or path.get_extension().to_lower() != "glb":
		return false
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		return false
	var source := doc.generate_scene(state) as Node3D
	if not source:
		return false
	var loaded := _load_study(source) or _load_legacy(source)
	source.free()
	return loaded

func _load_study(source: Node3D) -> bool:
	# Validate both feet before attaching anything: a failed study can fall back.
	var zones: Array[Transform3D] = []
	var placement := source.transform.scaled(Vector3.ONE * STUDY_SIZE)
	for side in SIDES:
		var skin := source.get_node_or_null(side + "Skin") as MeshInstance3D
		if not skin or not skin.mesh:
			return false
		var box := source.transform * skin.transform * skin.get_aabb()
		if not box.is_finite() or not box.has_volume() or box.size.z < 0.15 or box.get_longest_axis_size() > 0.4:
			return false
		for i in 10:
			var marker := source.get_node_or_null(side + "Zone%d" % i) as Node3D
			if not marker or marker.get_class() != "Node3D" or marker.get_child_count() != 0:
				return false
			var zone := source.transform * marker.transform
			var radius := zone.basis.x.length()
			var axis := zone.basis.y.length()
			if not zone.is_finite() or radius <= 0 or radius > 0.1 or axis <= 0 or axis > 0.4 \
					or not box.grow(radius).has_point(zone.origin):
				return false
			zones.append(placement * marker.transform)

	_zones = zones
	_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay.albedo_color = Color(1.0, 0.38, 0.18, 0.46)
	for side in SIDES:
		var foot := Node3D.new()
		foot.name = side
		foot.transform = placement
		add_child(foot)
		for part in source.get_children():
			if not part is MeshInstance3D or not part.mesh or not String(part.name).begins_with(side):
				continue
			var instance := _add_mesh(foot, part)
			var label := String(part.name).trim_prefix(side)
			instance.name = "FootShell" if label == "Skin" else label
			_study_material(instance, label)
	return true

static func _study_material(instance: MeshInstance3D, label: String) -> void:
	var base := instance.mesh.surface_get_material(0) as StandardMaterial3D
	if not base:
		return
	var nail := label.begins_with("Nail") or label.begins_with("Fold")
	var jewelry := label == "Pearls" or label == "Chain"
	if label == "Skin" or nail or jewelry:
		var studio := ShaderMaterial.new()
		studio.shader = preload("res://scripts/foot_study.gdshader")
		studio.set_shader_parameter("pigment", base.albedo_texture)
		studio.set_shader_parameter("relief", base.normal_texture)
		studio.set_shader_parameter("finish", base.roughness_texture)
		studio.set_shader_parameter("roughness", base.roughness)
		studio.set_shader_parameter("bump", base.normal_scale if base.normal_texture else 0.0)
		studio.set_shader_parameter("nail", nail)
		studio.set_shader_parameter("jewelry", jewelry)
		if jewelry:
			studio.set_shader_parameter("tint", base.albedo_color)
		instance.set_surface_override_material(0, studio)
	else:
		var trim := base.duplicate() as StandardMaterial3D
		trim.albedo_color *= Color(0.60, 0.54, 0.50)
		instance.set_surface_override_material(0, trim)

static func _add_mesh(foot: Node3D, part: MeshInstance3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = part.name
	instance.mesh = part.mesh
	instance.transform = part.transform
	foot.add_child(instance)
	return instance

func _load_legacy(source: Node3D) -> bool:
	var shell := source.get_node_or_null("FootShell") as MeshInstance3D
	if not shell or not shell.mesh or not _valid_bounds(shell.transform * shell.get_aabb()):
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
			var instance := _add_mesh(foot, part)
			if part == shell:
				instance.material_override = _shell
				continue
			var base: Material = part.mesh.surface_get_material(0)
			var mat: StandardMaterial3D = base.duplicate() if base is StandardMaterial3D else StandardMaterial3D.new()
			instance.material_override = mat
			_materials.append(mat)
	return true

static func _valid_bounds(box: AABB) -> bool:
	return box.position.distance_to(Vector3(-0.04, 0, -0.049)) < 0.01 \
		and box.end.distance_to(Vector3(0.052, 0.132, 0.18)) < 0.015

func volumes() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not _zones.is_empty():
		for zone in _zones:
			var world := global_transform * zone
			# The marker's Y column is the full segment, not a unit direction.
			var half_axis := world.basis.y * 0.5
			result.append({"kind":"capsule", "a":world.origin - half_axis,
				"b":world.origin + half_axis, "radius":world.basis.x.length()})
		return result
	for foot in get_children():
		for part in PARTS:
			result.append({"kind":"capsule", "a":foot.global_transform * (part[0] * 0.001),
				"b":foot.global_transform * (part[1] * 0.001), "radius":part[2] * SIZE * 0.001})
	return result

func set_hit_flash(active: bool) -> void:
	if flashing == active:
		return
	flashing = active
	if not _zones.is_empty():
		for foot in get_children():
			for part in foot.get_children():
				part.material_overlay = _overlay if active else null
		return
	_shell.set_shader_parameter("hit", active)
	for mat in _materials:
		mat.emission_enabled = active
		mat.emission = Color("ff7850")
		mat.emission_energy_multiplier = 0.7
