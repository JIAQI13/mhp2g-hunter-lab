class_name HunterView
extends Node3D

signal upswing_glow_changed(color: Color, energy: float)

const Aura = preload("res://scripts/charge_aura.gd")
const Avatar = preload("res://scripts/anime_avatar.gd")
const GLOW = preload("res://scripts/upswing_glow.gdshader")
const TINT_SECONDS := 0.20

# All adaptations live here, never in animator/collision/source damage contracts.
@export var hand_grip_adjustment: bool = true
var lift: float = 0.0
var avatar: Avatar
var vertices: Array[PackedVector3Array] = []
var appearance: Dictionary = {}
var weapon_pose: Array[Transform3D] = []
var weapon_in_hand := false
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
var _active_grip := Vector3.ZERO
var _back_extension := 0.0
var _weapon_shown: bool = true
var _charge := preload("res://scripts/charge_pose.gd").new()
var _upswing_level := -1
var _flash_age := INF
var _hit_flash := false
var _glow_visible := false
var _glow_color := Color.TRANSPARENT
var _glow_energy := 0.0
var _glow_passes: Array[ShaderMaterial] = []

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
	clear_charge()
	set_avatar("original")
	lift = 0.0
	for instance in _instances:
		remove_child(instance)
		instance.queue_free()
	_instances.clear()
	_meshes.clear()
	_surfaces.clear()
	_materials.clear()
	_glow_passes.clear()
	_weapon_locals.clear()
	appearance = parsed
	_animator_data = animator.data
	for part_id in range(7):
		var part: Dictionary = appearance.parts[part_id]
		var material_offset: int = _materials.size()
		var texture: Texture2D = load(part.texture.path)
		for source in part.materials:
			var material := StandardMaterial3D.new()
			material.albedo_texture = texture
			material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
			material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			material.alpha_scissor_threshold = 0.5
			material.roughness = 1.0
			_materials.append(material)
			var glow := ShaderMaterial.new()
			glow.shader = GLOW
			glow.set_shader_parameter(&"cutout", texture)
			_glow_passes.append(glow)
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

func set_avatar(mode: String, path := "") -> String:
	if avatar != null:
		avatar.free()
		avatar = null
	if _instances.size() != 7:
		return "original"
	for i in 6:
		_instances[i].visible = mode == "original"
	if mode == "original":
		return mode
	avatar = Avatar.new()
	avatar.name = "Avatar"
	var selected := avatar.configure(mode, path)
	add_child(avatar)
	_tint_avatar()
	return selected

func _tint_avatar() -> void:
	if avatar == null:
		return
	if _glow_visible:
		avatar.tint(_glow_color, _glow_energy)
	else:
		var material := _materials[0]
		avatar.tint(material.emission, material.emission_energy_multiplier if material.emission_enabled else 0.0)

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

func _held_mount(body: Array[Transform3D], hand: Transform3D, both := false) -> Transform3D:
	var palm := hand * _main_palm
	var span := body[SUPPORT_HAND] * _support_palm - palm
	var axis := hand.basis.z.normalized()
	# Follow the front hand only while it is actually on the shaft. In the
	# upswing it releases entirely; the main hand still owns direction and roll.
	var distance := span.length()
	var direction := span.normalized()
	var weight := smoothstep(0.92, 0.98, axis.dot(direction))
	weight *= smoothstep(10.0, 20.0, distance) * (1.0 - smoothstep(60.0, 75.0, distance))
	axis = direction if both else axis.lerp(direction, weight).normalized()
	# Blade +Z follows the attack axis; its long -X edge leads the +X swing.
	var width := -hand.basis.x.slide(axis).normalized()
	var basis := Basis(width, axis.cross(width), axis) * _weapon_locals[0].basis.z.length()
	return Transform3D(basis, palm - basis * _rear_grip)

func set_upswing(holding: bool, level: int, color: Color, delta: float, rules: Resource) -> void:
	if not holding:
		if _upswing_level >= 0:
			_upswing_level = -1
			_flash_age = INF
			_charge.stop_breath()
			_set_glow(Color.TRANSPARENT, 0.0)
		return
	var dt := maxf(0.0, delta)
	_charge.breathe(dt, rules)
	level = maxi(0, level)
	if level > maxi(0, _upswing_level):
		_flash_age = 0.0
	elif level < _upswing_level:
		_flash_age = INF
	else:
		_flash_age += dt
	_upswing_level = level
	# Sample the Tween on the caller's render clock, not a second SceneTree clock.
	var energy: float = rules.glow_energy
	if _flash_age < rules.flash_seconds:
		var peak: float = rules.glow_flash
		energy = Tween.interpolate_value(peak, energy - peak, _flash_age, rules.flash_seconds,
			Tween.TRANS_QUAD, Tween.EASE_OUT)
	_set_glow(color, energy)

func bind_upswing_glow(receiver: Callable) -> void:
	upswing_glow_changed.connect(receiver)
	if _glow_visible:
		receiver.call(_glow_color, _glow_energy)

func _set_glow(color: Color, energy: float) -> void:
	var enabled := not _hit_flash and energy > 0.0 and color.a > 0.0
	var retint := color != _glow_color or not _glow_visible
	var changed := retint or energy != _glow_energy
	_glow_color = color
	_glow_energy = energy
	if enabled == _glow_visible and (not enabled or not changed):
		return
	for i in _glow_passes.size():
		var glow := _glow_passes[i]
		if enabled:
			if retint:
				glow.set_shader_parameter(&"glow_color", color)
			glow.set_shader_parameter(&"glow_energy", energy)
		if enabled != _glow_visible:
			_materials[i].next_pass = glow if enabled else null
	_glow_visible = enabled
	_tint_avatar()
	upswing_glow_changed.emit(color, energy if enabled else 0.0)

func set_hit_flash(active: bool) -> void:
	if _hit_flash != active:
		_hit_flash = active
		_set_glow(_glow_color, _glow_energy)
	var color := Color("ff7850") if active else Color.BLACK
	var energy := 0.7 if active else 0.0
	# Clearing a hit reveals the remaining tier pulse, not a fresh flash.
	if not active and _upswing_level < 0 and _charge.tier_level > 0 and _charge.elapsed < TINT_SECONDS:
		color = Aura.TINT[_charge.tier_level - 1]
		energy = (0.10 + 0.04 * _charge.tier_level) * (1.0 - smoothstep(0.0, TINT_SECONDS, _charge.elapsed))
	# sync() and the player damage indicator can request the same state twice.
	if not _materials.is_empty() and _materials[0].emission == color and _materials[0].emission_energy_multiplier == energy:
		return
	for material in _materials:
		material.emission_enabled = energy > 0.0
		material.emission = color
		material.emission_energy_multiplier = energy
	_tint_avatar()

func set_weapon_visible(shown: bool) -> void:
	_weapon_shown = shown
	if _instances.size() == 7:
		_instances[6].visible = shown

func charge_tier(level: int, animator: HunterAnimator) -> void:
	if level > 0 and is_same(animator.data, _animator_data):
		_charge.tier(level, animator.world_pose)

func advance_charge(delta: float, level: int) -> void:
	_charge.advance(delta, level)

func set_shoulder(weight: float) -> void:
	_charge.shoulder = clampf(weight, 0.0, 1.0)

func clear_charge() -> void:
	set_upswing(false, 0, Color.TRANSPARENT, 0.0, null)
	_charge.release()
	set_shoulder(0.0)
	set_hit_flash(false)

func sync_transform(state: Dictionary) -> void:
	position = state.position * 0.01
	rotation.y = int(state.yaw) * TAU / 65536.0

func sync(state: Dictionary, animator: HunterAnimator, show_weapon: bool = true) -> void:
	sync_transform(state)
	set_weapon_visible(show_weapon)
	set_hit_flash(int(state.get("hard",0)) > 0 or int(state.get("slow",0)) > 0)
	update_pose(animator, bool(int(state.get("flags410",0)) & 8))

# Simulation may run several steps before a redraw. Sample the shared grip
# without rebuilding the skinned character mesh for each intermediate pose.
func sample_weapon_mount(state: Dictionary, animator: HunterAnimator) -> Transform3D:
	sync_transform(state)
	_build_weapon_pose(animator, bool(int(state.flags410) & 8))
	return display_weapon_mount()

# Read after sync(). Converts sword model cm to HunterView-local metres,
# including the same lift as the skinned meshes. Never advances the spring.
func display_weapon_mount() -> Transform3D:
	var mount := weapon_pose[0]
	return Transform3D(mount.basis * 0.01, mount.origin * 0.01 + Vector3.UP * lift)

func _back_mount(body: Array[Transform3D]) -> Transform3D:
	var attach: Dictionary = appearance.weapon_attachment
	var parent: Transform3D = body[int(attach.bone)]
	parent.origin = parent * _vector(attach.translation)
	return parent * _weapon_locals[0]

# Display timing from the glove paths, not gameplay events. The controller
# changes flags410 before the reach. Sample time stays put during a blend.
# x: leave back, y: turn blade in right hand, z: left takes the rear wrap.
func _handoff(animator: HunterAnimator, drawn: bool) -> Vector3:
	var t := animator._previous_frames[0]
	match animator.tracks[0].clip:
		"1002:0":
			return Vector3(smoothstep(6, 12, t), smoothstep(10, 30, t), smoothstep(34, 38, t))
		"1431:0":
			return Vector3(smoothstep(0, 4, t), smoothstep(0, 16, t), smoothstep(12, 16, t))
		"1410:0":
			# Early release branches at GE10, after the 1431 sample at 8.
			return Vector3(1, smoothstep(0, 16, t + 10), smoothstep(4, 8, t))
		"1412:0":
			# The guard blend captures its incoming clip. A raised guard
			# or recoil recovery must never pull the sword back to the spine.
			if animator.tracks[0].old_clip in ["1:0", "403:0", "3:0", "49:0", "8:0", "30:0", "42:0"]:
				return Vector3(smoothstep(0, 6, t), 1, smoothstep(7, 10, t))
		"1003:0":
			return Vector3.ONE - Vector3(smoothstep(34, 40, t), smoothstep(12, 36, t), smoothstep(10, 14, t))
		"1017:0":
			return Vector3.ONE - Vector3(smoothstep(40, 46, t), smoothstep(18, 42, t), smoothstep(16, 22, t))
	return Vector3.ONE if drawn else Vector3.ZERO

# The animation holds whole-unit poses. Only interpolate wrist orientation
# between samples, never the palm position or the gameplay skeleton.
func _draw_wrist(animator: HunterAnimator, t: float, right: Transform3D) -> Basis:
	var wrist := right.basis.orthonormalized()
	if t == floor(t):
		return wrist
	var next := {}
	for track in animator.tracks:
		next.merge(animator._sample(animator.data.clips[track.clip], ceil(t)))
	var bone := SUPPORT_HAND
	var target := Basis.IDENTITY
	while bone >= 0:
		target = next[bone].rotation * target
		bone = animator.data.bones[bone].parent
	return wrist.slerp(target.orthonormalized(), t - floor(t))

func _transfer_mount(animator: HunterAnimator, body: Array[Transform3D], hand: Transform3D, phase: Vector3) -> Transform3D:
	var right := body[SUPPORT_HAND]
	var palm := right * _support_palm
	var scale_z := _weapon_locals[0].basis.z.length()
	# The shaft agrees with wrist +Z at both ends but the edge is reversed.
	# Give the half-turn a fixed winding instead of flipping at +/- PI.
	var t := animator._previous_frames[0]
	var basis := _draw_wrist(animator, t, right) * Basis(Vector3.BACK, (phase.y - 1.0) * PI)
	var grip := Vector3(_rear_grip.x, 0, -12.0)
	if animator.tracks[0].clip == "1002:0":
		# Lead the wrist into the fast over-shoulder arc, then let the tip
		# trail through the catch. The pivot stays inside the right palm.
		var arc := smoothstep(19, 28, t) - 2 * smoothstep(27, 34, t) + smoothstep(33, 38, t)
		basis = Basis(Vector3(1, 0.5, 0).normalized(), 0.30 * arc) * basis
		grip.z -= 8.0 * smoothstep(16, 30, t)
	if phase.x < 1.0:
		var back := _back_mount(body)
		basis = back.basis.orthonormalized().slerp(basis, phase.x)
		palm = (back * grip).lerp(palm, phase.x)
	elif phase.z > 0.0:
		var held := _held_mount(body, hand, true)
		basis = basis.slerp(held.basis.orthonormalized(), phase.z)
		var span := palm.distance_to(hand * _main_palm)
		grip.z = lerpf(grip.z, _rear_grip.z + span / scale_z, phase.z)
	basis *= scale_z
	_active_grip = grip
	return Transform3D(basis, palm - basis * grip)

func _guard_mount(animator: HunterAnimator, body: Array[Transform3D], hand: Transform3D, phase: Vector3) -> Transform3D:
	var t := animator._previous_frames[0]
	var left := hand * _main_palm
	var right := body[SUPPORT_HAND] * _support_palm
	var axis := (right - left).normalized()
	# The wrists counter-rotate as the front glove braces the flat of the
	# blade. Keep the shaft between the palms and roll the edge downwards.
	var width := Vector3(0.5, 0, -1).lerp(Vector3.DOWN, smoothstep(0, 16, t)).slide(axis).normalized()
	var basis := Basis(width, axis.cross(width), axis)
	var scale_z := _weapon_locals[0].basis.z.length()
	if phase.z < 1.0:
		var back := _back_mount(body)
		# Before the front hand arrives its changing axis crosses 180
		# degrees from the back. Lead out to the right to fix the winding.
		var side := Basis(Vector3.FORWARD, Vector3.DOWN, Vector3.LEFT)
		basis = side.slerp(basis, smoothstep(2, 8, t))
		# The shoulders are already turning. Share the arc across the
		# whole reach instead of adding a second speed peak in the middle.
		var turn := lerpf(t / 10.0, smoothstep(0, 10, t), 0.5)
		basis = back.basis.orthonormalized().slerp(basis, turn)
		_active_grip = Vector3(_rear_grip.x, 0, -12)
		var pivot := (back * _active_grip).lerp(right, phase.x)
		_active_grip.z = lerpf(_active_grip.z, _rear_grip.z + right.distance_to(left) / scale_z, phase.z)
		basis *= scale_z
		return Transform3D(basis, pivot - basis * _active_grip)
	var held := _held_mount(body, hand)
	basis = basis.slerp(held.basis.orthonormalized(), smoothstep(16, 22, t)) * scale_z
	return Transform3D(basis, left - basis * _rear_grip)

func _build_weapon_pose(animator: HunterAnimator, drawn: bool, body: Array[Transform3D] = []) -> void:
	if body.is_empty():
		body = animator.world_pose
	weapon_pose.clear()
	var hand := body[int(appearance.visual_binding.hand_bone)]
	var phase := _handoff(animator, drawn) if hand_grip_adjustment else Vector3.ZERO
	var held := phase.x > 0.0
	weapon_in_hand = held
	_active_grip = _rear_grip
	if not held:
		weapon_pose.append(_back_mount(body))
	elif animator.tracks[0].clip == "1412:0" and animator._previous_frames[0] < 22 and not animator.tracks[0].blend_remaining:
		weapon_pose.append(_guard_mount(animator, body, hand, phase))
	elif phase.z >= 1.0:
		weapon_pose.append(_held_mount(body, hand, animator.tracks[0].clip == "1017:0"))
	else:
		weapon_pose.append(_transfer_mount(animator, body, hand, phase))
	for i in range(1, _weapon_locals.size()):
		var ancestor := int(appearance.parts[6].bones[i].parent)
		var local := _weapon_local(i, held, not held and hand_grip_adjustment)
		weapon_pose.append(weapon_pose[ancestor] * local if ancestor >= 0 else local)
	weapon_grip = weapon_pose[0] * _active_grip if held else weapon_pose[0].origin
	var palm := hand * _main_palm if phase.z == 1 else body[SUPPORT_HAND] * _support_palm
	grip_error = weapon_grip.distance_to(palm) * 0.01 if phase.x == 1 else 0.0

func update_pose(animator: HunterAnimator, drawn: bool = true) -> void:
	if appearance.is_empty() or not is_same(animator.data, _animator_data):
		return
	var body := _charge.display(animator.world_pose)
	_build_weapon_pose(animator, drawn, body)
	if avatar != null:
		avatar.apply_pose(body, lift, _main_palm, _support_palm)
	vertices.clear()
	for mesh in _meshes:
		mesh.clear_surfaces()
	for instance in _instances:
		instance.position.y = lift
	_instances[6].visible = _weapon_shown
	for surface in _surfaces:
		var points := PackedVector3Array()
		if avatar != null and int(surface.part) != 6:
			vertices.append(points)
			continue
		var current: Array[Transform3D] = weapon_pose if int(surface.part) == 6 else body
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
