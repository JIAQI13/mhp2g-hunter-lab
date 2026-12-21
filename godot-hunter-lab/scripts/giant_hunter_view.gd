class_name GiantHunterView
extends HunterView

# Full original geometry, shared seven meshes; exact weighted local binds on GPU.
# Sandbox display adapter only. CPU HunterView remains the single-player/reference path.
static var _shared: Dictionary = {}
var _gpu_materials: Array[ShaderMaterial] = []

const SKIN_SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D skin_texture : source_color, filter_nearest;
uniform mat4 bones[25];
uniform mat4 bind_inverse[25];
void vertex() {
	int b0 = int(CUSTOM0.w);
	int b1 = int(CUSTOM1.w);
	int b2 = int(CUSTOM2.w);
	int b3 = int(UV2.x);
	vec4 point = bones[b0] * vec4(VERTEX, 1.0) * CUSTOM3.x;
	point += bones[b1] * vec4(CUSTOM0.xyz, 1.0) * CUSTOM3.y;
	point += bones[b2] * vec4(CUSTOM1.xyz, 1.0) * CUSTOM3.z;
	point += bones[b3] * vec4(CUSTOM2.xyz, 1.0) * CUSTOM3.w;
	VERTEX = point.xyz;
	vec3 normal = mat3(bones[b0] * bind_inverse[b0]) * NORMAL * CUSTOM3.x;
	normal += mat3(bones[b1] * bind_inverse[b1]) * NORMAL * CUSTOM3.y;
	normal += mat3(bones[b2] * bind_inverse[b2]) * NORMAL * CUSTOM3.z;
	normal += mat3(bones[b3] * bind_inverse[b3]) * NORMAL * CUSTOM3.w;
	NORMAL = normalize(normal);
}
void fragment() {
	vec4 texel = texture(skin_texture, UV);
	ALBEDO = texel.rgb;
	ALPHA = texel.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 1.0;
}
"""

func configure_shared(animator: HunterAnimator, parsed: Dictionary) -> bool:
	if _shared.is_empty() or not is_same(_shared.source, parsed):
		var reference := HunterView.new()
		if not reference.configure_shared(animator, parsed):
			reference.free()
			return false
		_shared = {"source": parsed, "meshes": [], "lift": reference.lift,
			"locals": reference._weapon_locals, "back": reference._back_mount, "hand": reference._hand_mount}
		var shader := Shader.new()
		shader.code = SKIN_SHADER
		_shared.shader = shader
		var bind_pose: Array[Transform3D] = []
		bind_pose.append_array(animator.world_pose)
		bind_pose.append_array(reference.weapon_pose)
		var bind_inverse: Array[Transform3D] = []
		for transform in bind_pose:
			transform.origin *= 0.01
			bind_inverse.append(transform.affine_inverse())
		_shared.bind_inverse = bind_inverse
		for part in range(7):
			_shared.meshes.append(_build_mesh(reference, part))
		reference.free()
	appearance = parsed
	_animator_data = animator.data
	lift = _shared.lift
	_weapon_locals = _shared.locals
	_back_mount = _shared.back
	_hand_mount = _shared.hand
	for part in range(7):
		var instance := MeshInstance3D.new()
		instance.mesh = _shared.meshes[part]
		# Animated bounds include the source clips and sandbox trajectory at the parent.
		instance.custom_aabb = AABB(Vector3(-4, -3, -4), Vector3(8, 8, 8))
		instance.position.y = lift
		var material := ShaderMaterial.new()
		material.shader = _shared.shader
		material.set_shader_parameter("skin_texture", load(parsed.parts[part].texture.path))
		material.set_shader_parameter("bind_inverse", _shared.bind_inverse)
		instance.material_override = material
		_gpu_materials.append(material)
		_instances.append(instance)
		add_child(instance)
	update_pose(animator)
	return true

static func _build_mesh(reference: HunterView, part: int) -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var custom3 := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var custom0 := PackedFloat32Array()
	var custom1 := PackedFloat32Array()
	var custom2 := PackedFloat32Array()
	var indices := PackedInt32Array()
	for s in range(reference._surfaces.size()):
		var surface: Dictionary = reference._surfaces[s]
		if surface.part != part: continue
		var offset := points.size()
		var posed: PackedVector3Array = reference.vertices[s]
		var source_normals := PackedVector3Array()
		source_normals.resize(posed.size())
		for i in range(0, surface.indices.size(), 3):
			var a: int = surface.indices[i]
			var b: int = surface.indices[i + 1]
			var c: int = surface.indices[i + 2]
			var normal: Vector3 = (posed[b] - posed[a]).cross(posed[c] - posed[a])
			source_normals[a] += normal
			source_normals[b] += normal
			source_normals[c] += normal
		for v in range(surface.vertices.size()):
			var vertex: Array = surface.vertices[v]
			assert(vertex.size() <= 4)
			var positions: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
			var bones := [0, 0, 0, 0]
			var weights := [0.0, 0.0, 0.0, 0.0]
			for j in range(vertex.size()):
				positions[j] = vertex[j].local_bind * 0.01
				bones[j] = vertex[j].bone + (21 if part == 6 else 0)
				weights[j] = vertex[j].weight
			points.append(positions[0])
			normals.append(source_normals[v].normalized())
			custom3.append_array(PackedFloat32Array(weights))
			uvs.append(surface.uvs[v])
			uv2.append(Vector2(bones[3], 0))
			custom0.append_array(PackedFloat32Array([positions[1].x, positions[1].y, positions[1].z, bones[0]]))
			custom1.append_array(PackedFloat32Array([positions[2].x, positions[2].y, positions[2].z, bones[1]]))
			custom2.append_array(PackedFloat32Array([positions[3].x, positions[3].y, positions[3].z, bones[2]]))
		for index in surface.indices: indices.append(index + offset)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_CUSTOM3] = custom3
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_CUSTOM0] = custom0
	arrays[Mesh.ARRAY_CUSTOM1] = custom1
	arrays[Mesh.ARRAY_CUSTOM2] = custom2
	arrays[Mesh.ARRAY_INDEX] = indices
	var flags := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM3_SHIFT)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return mesh

func update_pose(animator: HunterAnimator, drawn: bool = true) -> void:
	if appearance.is_empty(): return
	_build_weapon_pose(animator, drawn)
	var transforms: Array[Transform3D] = []
	transforms.append_array(animator.world_pose)
	transforms.append_array(weapon_pose)
	for i in range(transforms.size()):
		transforms[i].origin *= 0.01
	for material in _gpu_materials:
		material.set_shader_parameter("bones", transforms)
