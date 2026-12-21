class_name HunterView
extends Node3D

# All adaptations live here, never in animator/collision/source damage contracts.
@export var hand_grip_adjustment: bool = true
var lift: float = 0.0
var vertices: Array[PackedVector3Array] = []
var appearance: Dictionary = {}
var weapon_pose: Array[Transform3D] = []
var weapon_grip: Vector3 = Vector3.ZERO
var grip_error: float = 0.0
var _surfaces: Array[Dictionary] = []
var _materials: Array[StandardMaterial3D] = []
var _instances: Array[MeshInstance3D] = []
var _meshes: Array[ArrayMesh] = []
var _weapon_locals: Array[Transform3D] = []
var _animator_data: Dictionary = {}
var _back_mount := Transform3D.IDENTITY
var _hand_mount := Transform3D.IDENTITY
var _weapon_shown: bool = true

static func _vector(value: Array) -> Vector3:
	return Vector3(value[0], value[1], value[2])

static func _rows(value: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(value[0][0], value[1][0], value[2][0]),
		Vector3(value[0][1], value[1][1], value[2][1]),
		Vector3(value[0][2], value[1][2], value[2][2])),
		Vector3(value[0][3], value[1][3], value[2][3]))

static func _valid_rows(value: Variant) -> bool:
	if not value is Array or value.size() != 4:
		return false
	for row in value:
		if not row is Array or row.size() != 4:
			return false
		for scalar in row:
			if not HunterAnimator._number(scalar):
				return false
	return true

static func _valid_data(value: Variant) -> bool:
	if not value is Dictionary or value.get("schema_version") != 1 or value.get("display_scale") != 0.01 or value.get("axis_conversion") != "none":
		return false
	if not value.get("parts") is Array or value.parts.size() != 7:
		return false
	if not value.get("visual_binding") is Dictionary or not HunterAnimator._integer(value.visual_binding.get("hand_bone")) or value.visual_binding.hand_bone < 0 or value.visual_binding.hand_bone >= 21 or not _valid_rows(value.visual_binding.get("hand_mount_rows")):
		return false
	if not value.get("weapon_attachment") is Dictionary or not HunterAnimator._integer(value.weapon_attachment.get("bone")) or value.weapon_attachment.bone < 0 or value.weapon_attachment.bone >= 21:
		return false
	var offset = value.weapon_attachment.get("translation")
	if not offset is Array or offset.size() != 3:
		return false
	for scalar in offset:
		if not HunterAnimator._number(scalar):
			return false
	var expected: Array = [1877,2027,2059,2589,2927,3086,3389]
	for part_id in range(7):
		var part = value.parts[part_id]
		if not part is Dictionary or part.get("pack_id") != expected[part_id] or not part.get("bones") is Array:
			return false
		if part.bones.size() != [21,2,4,10,10,7,4][part_id]:
			return false
		for i in range(part.bones.size()):
			var bone = part.bones[i]
			if not bone is Dictionary or not HunterAnimator._integer(bone.get("parent")) or bone.parent < -1 or bone.parent >= i or not bone.get("defaults") is Array or bone.defaults.size() != 9:
				return false
			for scalar in bone.defaults:
				if not HunterAnimator._number(scalar):
					return false
			if part_id == 6 and not _valid_rows(bone.get("drawn_local_rows")):
				return false
		if not part.get("texture") is Dictionary or not part.texture.get("path") is String or not ResourceLoader.exists(part.texture.path, "Texture2D"):
			return false
		if not part.get("surfaces") is Array or part.surfaces.is_empty() or not part.get("materials") is Array:
			return false
		for surface in part.surfaces:
			if not surface is Dictionary or not HunterAnimator._integer(surface.get("material")) or surface.material < 0 or surface.material >= part.materials.size():
				return false
			if not surface.get("vertices") is Array or surface.vertices.is_empty() or not surface.get("uvs") is Array or surface.uvs.size() != surface.vertices.size():
				return false
			if not surface.get("indices") is Array or surface.indices.is_empty() or surface.indices.size() % 3 != 0:
				return false
			for index in surface.indices:
				if not HunterAnimator._integer(index) or index < 0 or index >= surface.vertices.size():
					return false
			for uv in surface.uvs:
				if not uv is Array or uv.size() != 2 or not HunterAnimator._number(uv[0]) or not HunterAnimator._number(uv[1]):
					return false
			for vertex in surface.vertices:
				if not vertex is Array or vertex.is_empty():
					return false
				var total: float = 0.0
				for influence in vertex:
					if not influence is Dictionary or not HunterAnimator._integer(influence.get("bone")) or influence.bone < 0 or influence.bone >= (4 if part_id == 6 else 21):
						return false
					if not HunterAnimator._number(influence.get("weight")) or influence.weight <= 0 or influence.weight > 1 or not influence.get("local_bind") is Array or influence.local_bind.size() != 3:
						return false
					for scalar in influence.local_bind:
						if not HunterAnimator._number(scalar):
							return false
					total += influence.weight
				if absf(total - 1.0) > 0.000001:
					return false
	return true

func configure(animator: HunterAnimator, path: String = "res://assets/hunter_appearance.json") -> bool:
	if animator == null or animator.data.get("body_pack") != 1877 or animator.world_pose.size() != 21 or not FileAccess.file_exists(path):
		return false
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not _valid_data(parsed):
		return false
	return configure_shared(animator, parsed)

func configure_shared(animator: HunterAnimator, parsed: Dictionary) -> bool:
	for i in range(21):
		if parsed.parts[0].bones[i].defaults != animator.data.bones[i].defaults or int(parsed.parts[0].bones[i].parent) != animator.data.bones[i].parent:
			return false
	for instance in _instances:
		remove_child(instance)
		instance.queue_free()
	_instances.clear()
	_meshes.clear()
	_surfaces.clear()
	_materials.clear()
	_weapon_locals.clear()
	appearance = parsed
	_animator_data = animator.data
	for part_id in range(7):
		var part: Dictionary = appearance.parts[part_id]
		var material_offset: int = _materials.size()
		for source in part.materials:
			var material := StandardMaterial3D.new()
			material.albedo_texture = load(part.texture.path)
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			material.alpha_scissor_threshold = 0.5
			material.roughness = 1.0
			_materials.append(material)
		var instance := MeshInstance3D.new()
		instance.name = "OriginalPack%d" % int(part.pack_id)
		var mesh := ArrayMesh.new()
		instance.mesh = mesh
		add_child(instance)
		_instances.append(instance)
		_meshes.append(mesh)
		for source in part.surfaces:
			var surface: Dictionary = source.duplicate(true)
			surface.part = part_id
			surface.material = int(surface.material) + material_offset
			surface.indices = PackedInt32Array(surface.indices)
			var uvs := PackedVector2Array()
			for uv in surface.uvs:
				uvs.append(Vector2(uv[0], uv[1]))
			surface.uvs = uvs
			for vertex in surface.vertices:
				for influence in vertex:
					influence.bone = int(influence.bone)
					influence.local_bind = _vector(influence.local_bind)
			_surfaces.append(surface)
	for bone in appearance.parts[6].bones:
		_weapon_locals.append(_rows(bone.drawn_local_rows))
	# Relative orientation is calibrated once from original drawn idle1001, not
	# reinterpreted by the main scene or collision consumers.
	_hand_mount = _rows(appearance.visual_binding.hand_mount_rows)
	_build_back_mount(animator)
	update_pose(animator, false)
	var min_y: float = INF
	for i in range(vertices.size()):
		if int(_surfaces[i].part) < 6:
			for point in vertices[i]:
				min_y = minf(min_y, point.y)
	lift = -min_y
	update_pose(animator, false)
	return true

func _build_back_mount(animator: HunterAnimator) -> void:
	var spine: Transform3D = animator.world_pose[10]
	var reference := Transform3D(spine.basis.orthonormalized(), spine.origin)
	var shoulders: Vector3 = (animator.world_pose[12].origin + animator.world_pose[16].origin) * 0.5
	var up: Vector3 = (shoulders - animator.world_pose[9].origin).normalized()
	var line: Vector3 = animator.world_pose[12].origin - animator.world_pose[16].origin
	var right: Vector3 = (line - up * line.dot(up)).normalized()
	var back: Vector3 = up.cross(right).normalized()
	var direction: Vector3 = (-up - right * 0.38).normalized()
	var mount := Transform3D(Basis(back.cross(direction), back, direction).scaled(Vector3.ONE * 0.55),
		shoulders + up * 16.0 + right * 15.0 + back * 14.0)
	_back_mount = reference.affine_inverse() * mount

func set_hit_flash(active: bool) -> void:
	for material in _materials:
		material.emission_enabled = active
		material.emission = Color("ff7850")
		material.emission_energy_multiplier = 0.7

func set_weapon_visible(shown: bool) -> void:
	_weapon_shown = shown
	if _instances.size() == 7:
		_instances[6].visible = shown

func sync_transform(state: Dictionary) -> void:
	position = state.position * 0.01
	rotation.y = int(state.yaw) * TAU / 65536.0

func sync(state: Dictionary, animator: HunterAnimator, show_weapon: bool = true) -> void:
	sync_transform(state)
	set_weapon_visible(show_weapon)
	set_hit_flash(int(state.get("hard",0)) > 0 or int(state.get("slow",0)) > 0)
	update_pose(animator, bool(int(state.get("flags410",0)) & 8))

func _build_weapon_pose(animator: HunterAnimator, drawn: bool) -> void:
	weapon_pose.clear()
	var attach: Dictionary = appearance.weapon_attachment
	var parent: Transform3D = animator.world_pose[int(attach.bone)]
	parent.origin = parent * _vector(attach.translation)
	if not drawn:
		var spine: Transform3D = animator.world_pose[10]
		parent = Transform3D(spine.basis.orthonormalized(), spine.origin) * _back_mount
	for i in range(4):
		var bone: Dictionary = appearance.parts[6].bones[i]
		var local: Transform3D = _weapon_locals[i]
		if not drawn and i == 0:
			local = Transform3D.IDENTITY
		var ancestor: int = int(bone.parent)
		weapon_pose.append((parent if ancestor < 0 else weapon_pose[ancestor]) * local)
	weapon_grip = weapon_pose[0].origin
	if drawn and hand_grip_adjustment:
		# Drive the whole original four-bone hierarchy by the hand, preserving its
		# internal node2 deformation. This rigid display binding is not original switching.
		var hand: Transform3D = animator.world_pose[int(appearance.visual_binding.hand_bone)]
		var desired := Transform3D(hand.basis.orthonormalized() * _hand_mount.basis, hand.origin)
		var correction: Transform3D = desired * weapon_pose[0].affine_inverse()
		for i in range(4):
			weapon_pose[i] = correction * weapon_pose[i]
		weapon_grip = weapon_pose[0].origin
	grip_error = weapon_grip.distance_to(animator.world_pose[14].origin) * 0.01 if drawn else 0.0

func update_pose(animator: HunterAnimator, drawn: bool = true) -> void:
	if appearance.is_empty() or not is_same(animator.data, _animator_data):
		return
	_build_weapon_pose(animator, drawn)
	vertices.clear()
	for mesh in _meshes:
		mesh.clear_surfaces()
	for instance in _instances:
		instance.position.y = lift
	_instances[6].visible = _weapon_shown
	for surface in _surfaces:
		var points := PackedVector3Array()
		var current: Array[Transform3D] = weapon_pose if int(surface.part) == 6 else animator.world_pose
		for vertex in surface.vertices:
			var point := Vector3.ZERO
			for influence in vertex:
				point += (current[influence.bone] * influence.local_bind) * float(influence.weight)
			points.append(point * 0.01)
		vertices.append(points)
		var normals := PackedVector3Array()
		normals.resize(points.size())
		for i in range(0, surface.indices.size(), 3):
			var a: int = surface.indices[i]
			var b: int = surface.indices[i+1]
			var c: int = surface.indices[i+2]
			var normal: Vector3 = (points[b]-points[a]).cross(points[c]-points[a])
			normals[a] += normal
			normals[b] += normal
			normals[c] += normal
		for i in range(normals.size()):
			normals[i] = normals[i].normalized()
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = surface.uvs
		arrays[Mesh.ARRAY_INDEX] = surface.indices
		var mesh: ArrayMesh = _meshes[int(surface.part)]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count()-1, _materials[int(surface.material)])
