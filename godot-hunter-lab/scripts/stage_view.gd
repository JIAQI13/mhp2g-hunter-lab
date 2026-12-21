class_name StageView
extends Node3D

const DATA_PATH := "res://assets/stage008_data.json"
var data: Dictionary = {}
var stage_transform := Transform3D.IDENTITY
var floor_body: StaticBody3D
var visual_mesh: MeshInstance3D
var ground_half_extent := 10.0

# Expand the controlled footprint continuously across all static groups.
# Outer scenery translates away from play bounds; source heights are unchanged.
func _layout_point(point: Vector3) -> Vector3:
	var ratio := ground_half_extent / 10.0
	point.x += clampf(point.x, -10.0, 10.0) * (ratio - 1.0)
	point.z += clampf(point.z, -10.0, 10.0) * (ratio - 1.0)
	return point

static func _number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))

static func _integer(value: Variant) -> bool:
	return _number(value) and float(value) == floorf(float(value))

static func _tuple(value: Variant, size: int) -> bool:
	if not value is Array or value.size() != size:
		return false
	for scalar in value:
		if not _number(scalar):
			return false
	return true

static func _vector(value: Array) -> Vector3:
	return Vector3(value[0], value[1], value[2])

static func load_data(path: String = DATA_PATH) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	return parsed if valid_data(parsed) else {}

static func valid_data(value: Variant) -> bool:
	if not value is Dictionary or value.get("schema_version") != 1 or value.get("stage_id") != 8 or value.get("resource_id") != 5764 or value.get("overlay_resource_id") != 5498:
		return false
	if value.get("source_center") != [12500.0, 0.0, 12500.0] or value.get("display_scale") != 0.01 or value.get("axis_conversion") != "none":
		return false
	if not value.get("textures") is Array or value.textures.size() != 3 or not value.get("surfaces") is Array or value.surfaces.size() != 3:
		return false
	for i in range(3):
		var texture: Variant = value.textures[i]
		if not texture is Dictionary or texture.get("path") != "res://assets/stage008_texture%d.png" % i or texture.get("image_index") != i or texture.get("palette") != 0 or texture.get("mode") != 4:
			return false
		var dimension: int = 64 if i == 0 else 128
		if texture.get("width") != dimension or texture.get("height") != dimension or not ResourceLoader.exists(texture.path, "Texture2D"):
			return false
	var counts := [[6, 3, 4, 0, 477, 304], [7, 3, 5, 2, 9581, 11363], [8, 4, 6, 1, 1738, 2162]]
	for s in range(3):
		var surface: Variant = value.surfaces[s]
		var expected: Array = counts[s]
		if not surface is Dictionary or surface.get("group_id") != expected[0] or surface.get("mesh_id") != expected[1] or surface.get("material_id") != expected[2] or surface.get("texture") != expected[3] or surface.get("draw_alpha_raw") != 128:
			return false
		if not surface.get("vertices") is Array or surface.vertices.size() != expected[4] or not surface.get("uvs") is Array or surface.uvs.size() != expected[4] or not surface.get("colors_rgba8") is Array or surface.colors_rgba8.size() != expected[4]:
			return false
		if not surface.get("indices") is Array or surface.indices.size() != expected[5] * 3 or not _tuple(surface.get("uv_scale_source"), 2) or not _tuple(surface.get("material_color_rgba8"), 4):
			return false
		for index in surface.indices:
			if not _integer(index) or index < 0 or index >= expected[4]:
				return false
		for i in range(int(expected[4])):
			if not _tuple(surface.vertices[i], 3) or not _tuple(surface.uvs[i], 2) or not _tuple(surface.colors_rgba8[i], 4):
				return false
			for channel in surface.colors_rgba8[i]:
				if not _integer(channel) or channel < 0 or channel > 255:
					return false
	var floor_data: Variant = value.get("floor")
	if not floor_data is Dictionary or floor_data.get("scope") != "controlled flat subset only; not full-map physics" or floor_data.get("display_bounds_xz") != [-10.0, 10.0, -10.0, 10.0] or floor_data.get("height") != 0 or not floor_data.get("triangles") is Array or floor_data.triangles.size() != 68:
		return false
	var area: float = 0.0
	for triangle in floor_data.triangles:
		if not triangle is Array or triangle.size() != 3:
			return false
		for point in triangle:
			if not _tuple(point, 3) or absf(point[1]) > 0.000001 or absf(point[0]) > 10.000001 or absf(point[2]) > 10.000001:
				return false
		var cross := (_vector(triangle[1]) - _vector(triangle[0])).cross(_vector(triangle[2]) - _vector(triangle[0]))
		if absf(cross.y) < 0.00000001:
			return false
		area += absf(cross.y) / 2.0
	return absf(area - 400.0) < 0.001

func configure(source: Dictionary = {}, collision_enabled: bool = true, half_extent: float = 10.0) -> bool:
	var incoming: Dictionary = load_data() if source.is_empty() else source
	if not valid_data(incoming) or not is_finite(half_extent) or half_extent < 10.0:
		return false
	ground_half_extent = half_extent
	var mesh := ArrayMesh.new()
	for surface in incoming.surfaces:
		var vertices := PackedVector3Array()
		var uvs := PackedVector2Array()
		var colors := PackedColorArray()
		for i in range(surface.vertices.size()):
			var point := _vector(surface.vertices[i])
			vertices.append(_layout_point(point))
			var uv := Vector2(surface.uvs[i][0], surface.uvs[i][1])
			uvs.append(uv * (ground_half_extent / 10.0) if surface.group_id == 8 else uv)
			var c: Array = surface.colors_rgba8[i]
			colors.append(Color(c[0] / 255.0, c[1] / 255.0, c[2] / 255.0, c[3] / 255.0))
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(surface.indices)
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var material := StandardMaterial3D.new()
		material.albedo_texture = load(incoming.textures[int(surface.texture)].path)
		var c: Array = surface.material_color_rgba8
		material.albedo_color = Color(c[0] / 255.0, c[1] / 255.0, c[2] / 255.0, c[3] / 255.0)
		material.vertex_color_use_as_albedo = true
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
	if visual_mesh != null:
		remove_child(visual_mesh)
		visual_mesh.queue_free()
	if floor_body != null:
		remove_child(floor_body)
		floor_body.queue_free()
	data = incoming
	visual_mesh = MeshInstance3D.new()
	visual_mesh.name = "Stage008StaticVisual"
	visual_mesh.mesh = mesh
	visual_mesh.transform = stage_transform
	add_child(visual_mesh)
	floor_body = StaticBody3D.new()
	floor_body.name = "Stage008ControlledFloor"
	floor_body.transform = stage_transform
	floor_body.collision_layer = 1 if collision_enabled else 0
	floor_body.collision_mask = 0
	var faces := PackedVector3Array()
	for triangle in incoming.floor.triangles:
		var a := _layout_point(_vector(triangle[0]))
		var b := _layout_point(_vector(triangle[1]))
		var c := _layout_point(_vector(triangle[2]))
		faces.append(a)
		# Concave physics winding is made upward; XZ uses the same ground adaptation.
		faces.append(b if (b - a).cross(c - a).y > 0 else c)
		faces.append(c if (b - a).cross(c - a).y > 0 else b)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	var collision := CollisionShape3D.new()
	collision.shape = shape
	floor_body.add_child(collision)
	add_child(floor_body)
	return true

func set_stage_transform(value: Transform3D) -> void:
	stage_transform = value
	if visual_mesh != null:
		visual_mesh.transform = value
	if floor_body != null:
		floor_body.transform = value
