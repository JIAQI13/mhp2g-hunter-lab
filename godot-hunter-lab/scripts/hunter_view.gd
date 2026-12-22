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
var _main_palm := Vector3.ZERO
var _support_palm := Vector3.ZERO
var _rear_grip := Vector3.ZERO
var _back_extension := 0.0
var _weapon_shown: bool = true

# Bone 17 is the forearm. The second glove follows its child.
const SUPPORT_HAND := 18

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
	if not value.get("visual_binding") is Dictionary or value.visual_binding.get("hand_bone") != 14 or not _valid_rows(value.visual_binding.get("hand_mount_rows")):
		return false
	if not value.get("weapon_attachment") is Dictionary or not HunterAnimator._integer(value.weapon_attachment.get("bone")) or value.weapon_attachment.bone < 0 or value.weapon_attachment.bone >= 21:
		return false
	var offset = value.weapon_attachment.get("translation")
	if not offset is Array or offset.size() != 3:
		return false
	for scalar in offset:
		if not HunterAnimator._number(scalar):
			return false
	if not value.parts[0] is Dictionary:
		return false
	var snow: bool = value.parts[0].get("pack_id") == 1920
	var expected := [1920,2027,2282,2636,2971,3288,3408] if snow else [1877,2027,2059,2589,2927,3086,3389]
	var counts := [21,2,7 if snow else 4,10,10,7,4]
	for part_id in range(7):
		var part = value.parts[part_id]
		if not part is Dictionary or part.get("pack_id") != expected[part_id] or not part.get("bones") is Array:
			return false
		if part.bones.size() != counts[part_id]:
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
		if not part.get("texture") is Dictionary or part.texture.get("path") != "res://assets/hunter_%d.png" % expected[part_id] or not ResourceLoader.exists(part.texture.path, "Texture2D"):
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
	_main_palm = _glove_center(int(appearance.visual_binding.hand_bone))
	_support_palm = _glove_center(SUPPORT_HAND)
	# 3408 has an asymmetric pommel and a flared guard. The rear wrap
	# leaves room for the 53 cm two-handed stance before the flare.
	var wrap := Vector3(0.4, 0, 18) if appearance.parts[6].pack_id == 3408 else Vector3(0, 0, 24)
	_rear_grip = Vector3(0, 0, _pommel_z(true)) + wrap
	# On fully node-2-bound handles the .73 compression moves the pommel
	# right into the guard. Keep at least 36 model units protruding on the back.
	_back_extension = maxf(0.0, _pommel_z(false) + 36.0)
	update_pose(animator, false)
	var min_y: float = INF
	for i in range(vertices.size()):
		if int(_surfaces[i].part) < 6:
			for point in vertices[i]:
				min_y = minf(min_y, point.y)
	lift = -min_y
	update_pose(animator, false)
	return true

func _glove_center(bone: int) -> Vector3:
	var center := Vector3.ZERO
	var count := 0
	for surface in _surfaces:
		if surface.part != 4:
			continue
		for vertex in surface.vertices:
			if vertex.size() != 1 or vertex[0].bone != bone:
				continue
			var p: Vector3 = vertex[0].local_bind
			if absf(p.x) > 4.0 and absf(p.x) < 14.0: # Exclude wrist seam and fingertips.
				center += p
				count += 1
	if count == 0:
		return Vector3(-9.4 if bone == SUPPORT_HAND else 9.4, -0.4, 0.7)
	return center / count

func _weapon_local(i: int, held: bool, back: bool) -> Transform3D:
	var local := _weapon_locals[i]
	if i == 2 and held:
		# Use the authored rest length in hand, without changing the raw mount.
		local.basis.z = local.basis.z.normalized() * float(appearance.parts[6].bones[i].defaults[2])
	elif i == 2 and back:
		local.origin.z -= _back_extension
	return local

func _pommel_z(held: bool) -> float:
	var bind: Array[Transform3D] = [Transform3D.IDENTITY]
	for i in range(1, _weapon_locals.size()):
		var parent := int(appearance.parts[6].bones[i].parent)
		var local := _weapon_local(i, held, false)
		bind.append(bind[parent] * local if parent >= 0 else local)
	var tail := INF
	for surface in _surfaces:
		if surface.part != 6:
			continue
		for vertex in surface.vertices:
			var p := Vector3.ZERO
			for influence in vertex:
				p += (bind[influence.bone] * influence.local_bind) * float(influence.weight)
			tail = minf(tail, p.z)
	return tail

func _held_mount(animator: HunterAnimator, hand: Transform3D) -> Transform3D:
	var palm := hand * _main_palm
	var span := animator.world_pose[SUPPORT_HAND] * _support_palm - palm
	var axis := hand.basis.z.normalized()
	# Follow the front hand only while it is actually on the shaft. In the
	# upswing it releases entirely; the main hand still owns direction and roll.
	var distance := span.length()
	var direction := span.normalized()
	var weight := smoothstep(0.92, 0.98, axis.dot(direction))
	weight *= smoothstep(10.0, 20.0, distance) * (1.0 - smoothstep(60.0, 75.0, distance))
	axis = axis.lerp(direction, weight).normalized()
	# Blade +Z follows the attack axis; its long -X edge leads the +X swing.
	var width := -hand.basis.x.slide(axis).normalized()
	var basis := Basis(width, axis.cross(width), axis) * _weapon_locals[0].basis.z.length()
	return Transform3D(basis, palm - basis * _rear_grip)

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
	var hand: Transform3D = animator.world_pose[int(appearance.visual_binding.hand_bone)]
	var held := drawn and hand_grip_adjustment
	if held:
		weapon_pose.append(_held_mount(animator, hand))
	else:
		# The source mount runs diagonally down the back in spine space. Do
		# not bake shoulder/chest motion from the frame configure() ran on.
		var attach: Dictionary = appearance.weapon_attachment
		var parent: Transform3D = animator.world_pose[int(attach.bone)]
		parent.origin = parent * _vector(attach.translation)
		weapon_pose.append(parent * _weapon_locals[0])
	for i in range(1, _weapon_locals.size()):
		var ancestor := int(appearance.parts[6].bones[i].parent)
		var local := _weapon_local(i, held, not drawn and hand_grip_adjustment)
		weapon_pose.append(weapon_pose[ancestor] * local if ancestor >= 0 else local)
	weapon_grip = weapon_pose[0] * _rear_grip if held else weapon_pose[0].origin
	grip_error = weapon_grip.distance_to(hand * _main_palm) * 0.01 if drawn else 0.0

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
