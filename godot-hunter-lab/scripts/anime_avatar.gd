extends Node3D

# The animator stays in centimetres. Only this display rig uses metres and
# fitted A-pose bind frames. Order is parent first, independent of GLB indices.
const TRUNK := [
	["Hips", "", Vector3(0, 0.947, 0), 2, "Hips"],
	["Spine", "Hips", Vector3(0, 1.080, 0), 9, "Spine"],
	["Chest", "Spine", Vector3(0, 1.232, 0), 10, "Spine1"],
	["UpperChest", "Chest", Vector3(0, 1.343, -0.010), 10, "Spine2"],
	["Neck", "UpperChest", Vector3(0, 1.430, -0.020), 19, "Neck"],
	["Head", "Neck", Vector3(0, 1.545, 0), 20, "Head"],
]
const LIMBS := [
	["Shoulder", "UpperChest", Vector3(0.040, 1.399, -0.020), 11, "Shoulder"],
	["UpperArm", "Shoulder", Vector3(0.180, 1.419, -0.020), 12, "Arm"],
	["LowerArm", "UpperArm", Vector3(0.400, 1.254, -0.020), 13, "ForeArm"],
	["Hand", "LowerArm", Vector3(0.608, 1.098, -0.020), 14, "Hand"],
	["UpperLeg", "Hips", Vector3(0.098, 0.914, 0), 3, "UpLeg"],
	["LowerLeg", "UpperLeg", Vector3(0.098, 0.490, 0.015), 4, "Leg"],
	["Foot", "LowerLeg", Vector3(0.098, 0.092, 0), 5, "Foot"],
	["Toes", "Foot", Vector3(0.098, 0.030, 0.145), 5, "ToeBase"],
]
const GLOW = preload("res://scripts/upswing_glow.gdshader")
const MERCENARY_GLB := "res://assets/desert_mercenary.glb"

var skeleton: Skeleton3D
var has_portrait := false
var _ids := {}
var _joints: Array = []
var _to_model := Transform3D.IDENTITY
var _to_rig := Transform3D.IDENTITY
var _rest := {}
var _palm := {}
var _alignment := {}
var _surfaces: Array[MeshInstance3D] = []
var _overlay := ShaderMaterial.new()

static func _layout() -> Array:
	var joints := TRUNK.duplicate()
	for side in ["Left", "Right"]:
		for limb in LIMBS:
			var parent: String = limb[1] if limb[1] in ["UpperChest", "Hips"] else side + limb[1]
			var pos: Vector3 = limb[2]
			var source: int = limb[3]
			if side == "Right":
				pos.x = -pos.x
				source += 4 if source >= 11 else 3
			joints.append([side + limb[0], parent, pos, source, side + limb[4]])
	return joints

static func build_rig() -> Skeleton3D:
	var rig := Skeleton3D.new()
	rig.name = "Swordsman"
	var origins := {"": Vector3.ZERO}
	for joint in _layout():
		var bone := rig.add_bone(joint[0])
		if joint[1] != "":
			rig.set_bone_parent(bone, rig.find_bone(joint[1]))
		rig.set_bone_rest(bone, Transform3D(Basis.IDENTITY, joint[2] - origins[joint[1]]))
		origins[joint[0]] = joint[2]
	rig.reset_bone_poses()
	return rig

static func character_path(filename: String) -> String:
	return OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character").path_join(filename)

func configure(mode: String, path: String) -> String:
	_joints = _layout()
	var builtin := "--builtin-avatar" in OS.get_cmdline_user_args()
	var actual := "preview"
	# The bundled body is independent of both personal GLB paths.
	if mode == "mercenary":
		if _load_body(MERCENARY_GLB):
			actual = "mercenary"
	elif mode == "auto" and not builtin:
		if path.is_empty():
			path = character_path("anime.glb")
		if _load_body(path):
			actual = "glb"
	if actual == "preview":
		skeleton = build_rig()
		add_child(skeleton)
		preload("res://scripts/anime_outfit.gd").build(skeleton)
		var portrait: Node3D = null if builtin else _portrait()
		has_portrait = portrait != null
		preload("res://scripts/anime_head.gd").build(skeleton, portrait)
		_map_bones(skeleton)
	_calibrate()
	_overlay.shader = GLOW
	for mesh in find_children("*", "MeshInstance3D", true, false):
		_surfaces.append(mesh)
	return actual

static func _portrait() -> Node3D:
	var path := character_path("humanoit-portrait.glb")
	if not FileAccess.file_exists(path):
		return null
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		return null
	var face := doc.generate_scene(state) as Node3D
	if not face:
		return null
	var has_mesh := face is MeshInstance3D or not face.find_children("*", "MeshInstance3D", true, false).is_empty()
	if not has_mesh or face is Skeleton3D or not face.find_children("*", "Skeleton3D", true, false).is_empty():
		face.free()
		return null
	return face

func _map_bones(rig: Skeleton3D) -> bool:
	var names := {}
	for i in rig.get_bone_count():
		var label := String(rig.get_bone_name(i)).trim_prefix("mixamorig").lstrip(":_")
		names[label] = i
	_ids.clear()
	for joint in _joints:
		var id: int = names.get(joint[0], names.get(joint[4], -1))
		if id < 0:
			return false
		_ids[joint[0]] = id
	for side in ["Left", "Right"]:
		_ids[side + "Finger"] = names.get(side + "MiddleProximal", names.get(side + "HandMiddle1", -1))
	return true

func _load_body(path: String) -> bool:
	if path.get_extension().to_lower() != "glb" or not FileAccess.file_exists(path):
		return false
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file(path, state) != OK:
		return false
	var scene := doc.generate_scene(state)
	if not scene:
		return false
	var rigs := scene.find_children("*", "Skeleton3D", true, false)
	if scene is Skeleton3D:
		rigs.push_front(scene)
	for rig in rigs:
		if not _map_bones(rig):
			continue
		var skinned := false
		for mesh in scene.find_children("*", "MeshInstance3D", true, false):
			if mesh.skin != null and mesh.mesh != null and mesh.get_node_or_null(mesh.skeleton) == rig:
				skinned = true
				break
		if not skinned:
			continue
		skeleton = rig
		var across := _bind("LeftUpperArm") - _bind("RightUpperArm")
		var up := _bind("Head") - (_bind("LeftFoot") + _bind("RightFoot")) * 0.5
		if not up.is_finite() or not across.is_finite() or up.length() < 0.0001 or across.cross(up).length() < 0.000001:
			continue
		# Remove exporter scene transforms once, outside the skeleton. This
		# preserves the relative transforms of skinned and rigid accessories.
		var world := Transform3D.IDENTITY
		var parent: Node = rig
		while parent:
			if parent is Node3D:
				world = parent.transform * world
			parent = parent.get_parent()
		if not world.is_finite() or absf(world.basis.determinant()) < 1e-12:
			continue
		var x := across.normalized()
		var z := x.cross(up).normalized()
		_to_model.basis = Basis(x, z.cross(x), z).transposed() * (1.453 / up.length())
		_to_rig = _to_model.affine_inverse()
		var holder := Node3D.new()
		holder.transform = _to_model * world.affine_inverse()
		holder.add_child(scene)
		add_child(holder)
		skeleton.reset_bone_poses()
		return true
	scene.free()
	push_warning("Avatar requires a compatible skinned GLB (Godot or Mixamo). Using preview.")
	return false

func _bind(key: String) -> Vector3:
	return skeleton.get_bone_global_rest(_ids[key]).origin

func _calibrate() -> void:
	for joint in _joints:
		var key: String = joint[0]
		_rest[key] = _to_model * skeleton.get_bone_global_rest(_ids[key])
		_alignment[key] = Basis.IDENTITY
	for side in ["Left", "Right"]:
		var arm := Vector3.RIGHT if side == "Left" else Vector3.LEFT
		var hand: String = side + "Hand"
		var forearm: Vector3 = _rest[hand].origin - _rest[side + "LowerArm"].origin
		var center := (arm if forearm.is_zero_approx() else forearm.normalized()) * 0.09
		if _ids[side + "Finger"] >= 0:
			var knuckle: Vector3 = _to_model * _bind(side + "Finger") - _rest[hand].origin
			if knuckle.length() > 0.01:
				center = knuckle * 0.8
		_palm[side] = _rest[hand].basis.inverse() * center
		_alignment[hand] = Basis(Quaternion(center.normalized(), arm))
		for link in [["UpperArm", "LowerArm"], ["LowerArm", "Hand"],
				["UpperLeg", "LowerLeg"], ["LowerLeg", "Foot"]]:
			var key: String = side + link[0]
			var direction: Vector3 = _rest[side + link[1]].origin - _rest[key].origin
			var target := Vector3.DOWN if link[0].ends_with("Leg") else arm
			if not direction.is_zero_approx():
				_alignment[key] = Basis(Quaternion(direction.normalized(), target))

func apply_pose(body: Array[Transform3D], lift: float, left: Vector3, right: Vector3) -> void:
	# Anchor the joints in source space, not the root node. Copying Euler
	# angles would lose the grip transfer, shrug, foot lock and bind roll.
	var floor_offset := Vector3.UP * lift
	for joint in _joints:
		var key: String = joint[0]
		var source: Transform3D = body[joint[3]]
		var rotation: Basis = source.basis.orthonormalized() * _alignment[key]
		var point := source.origin * 0.01
		match key:
			"Hips":
				var center: Vector3 = (_rest.LeftUpperLeg.origin + _rest.RightUpperLeg.origin) * 0.5
				point = (body[3].origin + body[6].origin) * 0.005 + rotation * (_rest.Hips.origin - center)
			"UpperChest":
				point += rotation * (_rest.UpperChest.origin - _rest.Chest.origin)
			"LeftHand", "RightHand":
				var side := "Left" if key == "LeftHand" else "Right"
				point = (source * (left if side == "Left" else right)) * 0.01
				point -= rotation * _rest[key].basis * _palm[side]
			"LeftToes", "RightToes":
				point += rotation * (_rest[key].origin - _rest[joint[1]].origin)
		var target := Transform3D(rotation * _rest[key].basis, point + floor_offset)
		skeleton.set_bone_global_pose(_ids[key], _to_rig * target)

func palm(left: bool) -> Vector3:
	var side := "Left" if left else "Right"
	return _to_model * skeleton.get_bone_global_pose(_ids[side + "Hand"]) * _palm[side]

func ankle(left: bool) -> Vector3:
	var key := "LeftFoot" if left else "RightFoot"
	return _to_model * skeleton.get_bone_global_pose(_ids[key]).origin

func tint(color: Color, energy: float) -> void:
	if energy > 0.0:
		_overlay.set_shader_parameter(&"glow_color", color)
		_overlay.set_shader_parameter(&"glow_energy", energy)
	var pass_material := _overlay if energy > 0.0 else null
	for mesh in _surfaces:
		if mesh.material_overlay != pass_material:
			mesh.material_overlay = pass_material
