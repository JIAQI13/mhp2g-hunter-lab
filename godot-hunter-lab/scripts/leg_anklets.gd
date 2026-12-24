extends RefCounted

const SAMPLES := 96
const BEADS := 16
const RADIUS := 0.0044
const SIDES := 8

# Fit both sides before adding either attachment. LegMesh leaves the bare
# surface in skeleton rest metres, independent of the eventual display scale.
static func attach(skeleton: Skeleton3D) -> bool:
	if not is_instance_valid(skeleton) or skeleton.is_inside_tree():
		return false
	var body := skeleton.get_node_or_null("Fitted body") as MeshInstance3D
	if not body or not body.mesh is ArrayMesh or body.mesh.get_surface_count() != 2 \
			or body.mesh.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES:
		return false
	var cloth := body.mesh.surface_get_material(1) as ShaderMaterial
	if not cloth or cloth.shader != preload("res://scripts/leg_mesh.gdshader"):
		return false
	var skin := body.mesh.surface_get_arrays(0)
	if skin[Mesh.ARRAY_INDEX] == null:
		return false
	var paths := {}
	for side in ["l", "r"]:
		var calf := skeleton.find_bone("calf_" + side)
		var foot := skeleton.find_bone("foot_" + side)
		if calf < 0 or foot < 0 or skeleton.get_bone_parent(foot) != calf \
				or skeleton.has_node("Anklet_" + side):
			return false
		var rest := skeleton.get_bone_global_rest(calf)
		var ankle := skeleton.get_bone_global_rest(foot).origin
		var up := ankle.direction_to(rest.origin)
		var left := Vector3.RIGHT.slide(up).normalized()
		if up.is_zero_approx() or left.is_zero_approx():
			return false
		# X points out on either leg. Tilt the loop lower at the front,
		# keeping it above the skin that bends with the foot during a raise.
		var outward := left if side == "l" else -left
		var front := left.cross(up)
		var plane := Transform3D(Basis(outward, up, front - up * 0.24), ankle + up * 0.055)
		var vertices: PackedVector3Array = skin[Mesh.ARRAY_VERTEX]
		var path := _loop(plane.affine_inverse() * vertices, skin[Mesh.ARRAY_INDEX])
		if path.is_empty():
			return false
		path = plane * path
		path.append(path[0] + outward * 0.012 - up * 0.042 - front * 0.003)
		paths[side] = rest.affine_inverse() * path

	for side in paths:
		var socket := BoneAttachment3D.new()
		socket.name = "Anklet_" + side
		skeleton.add_child(socket)
		socket.bone_name = "calf_" + side
		build(socket, paths[side])
	return true

# Both rigs supply a loop in rest metres followed by the pendant position.
static func build(socket: Node3D, path: PackedVector3Array) -> void:
	_part(socket, "Pearls", _pearls(path), Color8(255, 242, 241), 0.12, 0.21)
	_part(socket, "Chain", _chain(path), Color8(253, 199, 127), 0.40, 0.29)

# Intersect indexed skin triangles with Y = 0 in the sloping frame. Each
# straddling triangle contributes a segment, including across UV seams.
static func _loop(p: PackedVector3Array, indices: PackedInt32Array) -> PackedVector3Array:
	var edges := PackedVector2Array()
	var bounds := Rect2()
	for i in range(0, indices.size(), 3):
		var a := p[indices[i]]
		var b := p[indices[i + 1]]
		var c := p[indices[i + 2]]
		if (a.y < 0) == (b.y < 0) and (a.y < 0) == (c.y < 0):
			continue
		# Put the lone vertex on its side of the plane first.
		if (a.y < 0) == (b.y < 0):
			var swap := a
			a = c
			c = swap
		elif (a.y < 0) == (c.y < 0):
			var swap := a
			a = b
			b = swap
		var u := a.lerp(b, a.y / (a.y - b.y))
		var v := a.lerp(c, a.y / (a.y - c.y))
		if maxf(u.length(), v.length()) > 0.08: # Exclude the opposite ankle.
			continue
		for point in [Vector2(u.x, u.z), Vector2(v.x, v.z)]:
			if edges.is_empty():
				bounds.position = point
			bounds = bounds.expand(point)
			edges.append(point)

	var center := bounds.get_center()
	var loop := PackedVector3Array()
	for i in SAMPLES:
		var ray := Vector2.from_angle(TAU * i / SAMPLES)
		var radius := 0.0
		for j in range(0, edges.size(), 2):
			var a := edges[j] - center
			var b := edges[j + 1] - center
			var da := ray.cross(a)
			var db := ray.cross(b)
			if (da < 0) != (db < 0):
				radius = maxf(radius, ray.dot(a.lerp(b, da / (da - db))))
		if radius <= 0.0:
			return PackedVector3Array()
		var point := center + ray * (radius + RADIUS)
		loop.append(Vector3(point.x, 0, point.y))
	return loop

static func _pearls(path: PackedVector3Array) -> ArrayMesh:
	var pearl := SphereMesh.new()
	pearl.radius = RADIUS
	pearl.height = 2.0 * RADIUS
	pearl.radial_segments = 16
	pearl.rings = 9
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# The last entry is the pendant.
	for i in range(0, path.size(), SAMPLES / BEADS):
		st.append_from(pearl, 0, Transform3D(Basis.IDENTITY, path[i]))
	return st.commit()

static func _chain(path: PackedVector3Array) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lateral := path[SAMPLES / 2].direction_to(path[0])
	var axis := lateral.cross(path[SAMPLES / 4] - path[0]).normalized()
	# Shared cross sections keep the fine gold wire continuous at the bends.
	for i in SAMPLES:
		var tangent := path[(i - 1 + SAMPLES) % SAMPLES].direction_to(path[(i + 1) % SAMPLES])
		_section(st, path[i], tangent, axis, 0.00085)
		_join(st, i, (i + 1) % SAMPLES)
	var stem := path[0].direction_to(path[-1])
	_section(st, path[0], stem, lateral, 0.0008)
	_section(st, path[-1], stem, lateral, 0.0008)
	_join(st, SAMPLES, SAMPLES + 1)
	return st.commit()

static func _section(st: SurfaceTool, center: Vector3, tangent: Vector3, axis: Vector3, radius: float) -> void:
	var u := tangent.cross(axis).normalized()
	var v := tangent.cross(u)
	for i in SIDES:
		var angle := TAU * i / SIDES
		var normal := u * cos(angle) + v * sin(angle)
		st.set_normal(normal)
		st.add_vertex(center + normal * radius)

static func _join(st: SurfaceTool, a: int, b: int) -> void:
	for i in SIDES:
		var j := (i + 1) % SIDES
		for index in [a * SIDES + i, b * SIDES + i, a * SIDES + j,
				a * SIDES + j, b * SIDES + i, b * SIDES + j]:
			st.add_index(index)

static func _part(socket: Node3D, label: String, mesh: ArrayMesh, tint: Color,
		metallic: float, roughness: float) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.metallic = metallic
	mat.roughness = roughness
	mesh.surface_set_material(0, mat)
	var part := MeshInstance3D.new()
	part.name = label
	part.mesh = mesh
	part.set_meta("study_material", label)
	socket.add_child(part)
