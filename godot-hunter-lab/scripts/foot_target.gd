extends Node3D

const LegMesh = preload("res://scripts/leg_mesh.gd")
const LegAnklets = preload("res://scripts/leg_anklets.gd")
const LegMotion = preload("res://scripts/leg_motion.gd")
const LegProportions = preload("res://scripts/leg_proportions.gd")
const LegZones = preload("res://scripts/leg_zones.gd")
const CLIPS := ["FootShift", "FootRaise", "FootSpread", "FootCurl", "FootStand"]
const LABELS := ["重心转移", "提踵", "张趾", "蜷趾", "站立"]
const CLIP_FPS := 30
const CLIP_TICKS := 4 * CLIP_FPS
const RETURN_TICKS := 10
const STUDY_SIZE := 11.0
const DANCE_AXES := Basis(Vector3.LEFT, Vector3.UP, Vector3.FORWARD)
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
var rig: Skeleton3D
var _motion: LegMotion
var _legs: LegZones
var _model: Node3D
var _training_transform: Transform3D
var _dance_transform: Transform3D
var _parts: Array[MeshInstance3D] = []
var _selected := -1
var _tick := 0
var _return_left := 0
var _outgoing := 0
var paused := false

func configure(path: String) -> bool:
	if not path.is_empty():
		return _load_glb(path)
	var folder := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character")
	for file in ["Footsie-2.glb", "foot-study.glb", "foot-target.glb"]:
		if _load_glb(folder.path_join(file)):
			return true
	return false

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
	if _load_legs(source):
		return true
	var loaded := _load_study(source) or _load_legacy(source)
	source.free()
	return loaded

func _load_legs(source: Node3D) -> bool:
	if source.find_children("*", "Skeleton3D", true, false).is_empty():
		return false
	var skeleton := LegMesh.prepare(source)
	if not skeleton:
		return false
	var motion := LegMotion.new()
	var zones := LegZones.new()
	if not motion.bind(skeleton):
		return false
	# Use the distal joints as the landmark instead of requiring the separate nail meshes.
	var anchor := Vector3.ZERO
	for suffix in ["_l", "_r"]:
		var index := skeleton.find_bone("bigtoe_02" + suffix)
		if index < 0:
			return false
		anchor += skeleton.get_bone_global_rest(index).origin * 0.5
	# Keep the original placement landmark even when changing the bind pose.
	LegProportions.fit(skeleton, motion)
	if not motion.bind(skeleton) or not zones.bind(skeleton) or not LegAnklets.attach(skeleton):
		return false
	var n: Node3D = skeleton
	var rig_to_source := Transform3D.IDENTITY
	while n != source:
		anchor = n.transform * anchor
		rig_to_source = n.transform * rig_to_source
		n = n.get_parent() as Node3D
	anchor = source.transform * anchor
	anchor.y = 0
	var facing := Basis(Vector3.UP, PI + 0.20)
	var placement := Transform3D(facing, Vector3(0, 0, -0.125) - facing * anchor)
	source.transform = placement.scaled(Vector3.ONE * STUDY_SIZE) * source.transform
	_model = source
	_training_transform = source.transform
	# Dance uses the stage origin, not the training toe landmark or its yaw.
	var stage := Transform3D(DANCE_AXES, Vector3.ZERO).scaled(Vector3.ONE * STUDY_SIZE)
	_dance_transform = stage * rig_to_source.affine_inverse()
	rig = skeleton
	_motion = motion
	_legs = zones
	for part in source.find_children("*", "MeshInstance3D", true, false):
		_parts.append(part)
		if part.skin:
			_study_material(part, "Skin", 0, true)
		elif part.has_meta("study_material"):
			_study_material(part, part.get_meta("study_material"), 0, true)
		else:
			# The fitted export combines each nail and fold in one mesh.
			_study_material(part, "Nail", 0, true)
			_study_material(part, "Fold", 1, true)
	_setup_overlay()
	add_child(source)
	rewind()
	return true

func _setup_overlay() -> void:
	_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_overlay.albedo_color = Color(1.0, 0.38, 0.18, 0.46)

func _clip() -> int:
	if _selected >= 0:
		return _selected
	return 0 if _return_left else floori(float(_tick) / CLIP_TICKS)

func motion_label() -> String:
	var mode := "暂停" if paused else ("轮播" if _selected < 0 else "循环")
	return "%s · %s" % [mode, LABELS[_clip()]]

func pose_dance(pose: Dictionary) -> void:
	if not is_instance_valid(rig):
		return
	# Goals already include the turn. Solve in the dancer's frame and place
	# the whole rig from its fixed stage transform, never the previous frame.
	var facing := Basis(Vector3.UP, pose.get("yaw", 0.0))
	var placement := Transform3D(facing, Vector3.ZERO) * _dance_transform
	if _model.transform != placement:
		_model.transform = placement
	var to_rig := DANCE_AXES * facing.transposed()
	var left: Vector3 = pose.left
	var right: Vector3 = pose.right
	_motion.dance(to_rig * left / STUDY_SIZE, to_rig * right / STUDY_SIZE,
		pose.left_pitch, pose.right_pitch, pose.weight, pose.dip / STUDY_SIZE,
		pose.get("left_yaw", 0.0), pose.get("right_yaw", 0.0))

func rewind() -> void:
	if _model.transform != _training_transform:
		_model.transform = _training_transform
	_tick = 0
	_return_left = 0
	_motion.sample(CLIPS[_clip()], 0.0)

func next_motion() -> void:
	var previous := _clip()
	_selected = wrapi(_selected + 1, -1, CLIPS.size())
	if _return_left:
		return
	if previous == _selected:
		_tick %= CLIP_TICKS
	elif _tick % CLIP_TICKS == 0 or previous == CLIPS.find("FootStand"):
		rewind()
	else:
		# Ease the previous gesture out before switching. Re-solve IK rather
		# than interpolating ankle transforms, so the forefeet stay planted.
		_outgoing = previous
		_return_left = RETURN_TICKS

func advance_motion() -> void:
	if paused:
		return
	if _return_left:
		_return_left -= 1
		if _return_left == 0:
			rewind()
		else:
			var strength := smoothstep(0.0, RETURN_TICKS, _return_left)
			_motion.sample(CLIPS[_outgoing], float(_tick % CLIP_TICKS) / CLIP_FPS, strength)
		return
	# The lab speed slider and local hit resistance affect this clock, not redraws.
	_tick = (_tick + 1) % (CLIP_TICKS * CLIPS.size())
	_motion.sample(CLIPS[_clip()], float(_tick % CLIP_TICKS) / CLIP_FPS)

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
	_setup_overlay()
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

# Sample the front of each ankle on the original atlas. Pass UVs rather
# than reading the large texture back to the CPU or assuming a skin tone.
static func _ankle_uv(body: MeshInstance3D) -> PackedVector2Array:
	var skeleton := body.get_node(body.skeleton) as Skeleton3D
	var arrays := body.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var probes := PackedVector2Array()
	for side in ["_l", "_r"]:
		var ankle := skeleton.get_bone_global_rest(skeleton.find_bone("foot" + side)).origin
		var knee := skeleton.get_bone_global_rest(skeleton.find_bone("calf" + side)).origin
		for height in [0.145, 0.185]:
			var point := ankle.lerp(knee, inverse_lerp(ankle.y, knee.y, height)) + Vector3.BACK * 0.04
			var closest := 0
			for i in vertices.size():
				if vertices[i].distance_squared_to(point) < vertices[closest].distance_squared_to(point):
					closest = i
			probes.append(arrays[Mesh.ARRAY_TEX_UV][closest])
	return probes

static func _study_material(instance: MeshInstance3D, label: String, surface := 0, illustrated := false) -> void:
	var base := instance.mesh.surface_get_material(surface) as StandardMaterial3D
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
		studio.set_shader_parameter("illustrated", illustrated)
		if illustrated and label == "Skin":
			studio.set_shader_parameter("ankle_uv", _ankle_uv(instance))
		if jewelry:
			studio.set_shader_parameter("tint", base.albedo_color)
		instance.set_surface_override_material(surface, studio)
	else:
		var trim := base.duplicate() as StandardMaterial3D
		trim.albedo_color *= Color(0.60, 0.54, 0.50)
		instance.set_surface_override_material(surface, trim)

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
	if rig:
		return _legs.volumes()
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
	if rig:
		for part in _parts:
			part.material_overlay = _overlay if active else null
		return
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
