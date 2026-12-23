extends RefCounted

# Footsie-2's generated body is one mesh in skeleton metres. Never attach the
# source to the tree here, even temporarily: an unsupported import stays intact.
static func prepare(source: Node3D) -> Skeleton3D:
	if not source or source.is_inside_tree() or source.get_child_count() != 1:
		return null
	var rig := source.get_node_or_null("Footsie-2/Skeleton/Skeleton3D") as Skeleton3D
	if not rig or rig.get_parent().get_child_count() != 1 \
			or rig.get_parent().get_parent().get_child_count() != 1:
		return null
	var body := rig.get_node_or_null("Fitted body") as MeshInstance3D
	var head := rig.get_node_or_null("head") as BoneAttachment3D
	if not head or not body or not _supported(rig, body):
		return null
	var skin := body.get_active_material(0) as StandardMaterial3D
	if not skin or not skin.albedo_texture or not skin.normal_texture or not skin.roughness_texture:
		return null
	var tailor := new()
	var mesh := tailor._cut(rig, body.mesh.surface_get_arrays(0), skin)
	if not mesh:
		return null
	body.mesh = mesh
	head.free()
	return rig

static func _supported(rig: Skeleton3D, body: MeshInstance3D) -> bool:
	if not body.mesh is ArrayMesh or body.mesh.get_surface_count() != 1 \
			or body.mesh.surface_get_primitive_type(0) != Mesh.PRIMITIVE_TRIANGLES \
			or body.mesh.surface_get_name(0) != "Character surface" \
			or body.material_override or body.get_surface_override_material(0) or body.get_child_count() != 0 \
			or not body.skin or body.get_node_or_null(body.skeleton) != rig \
			or rig.get_bone_count() != 342 or body.skin.get_bind_count() != rig.get_bone_count():
		return false
	for i in rig.get_bone_count():
		if body.skin.get_bind_bone(i) != i:
			return false
	for bone in ["pelvis", "spine_02", "clavicle_l", "thigh_l", "thigh_r", "calf_l", "calf_r", "foot_l", "foot_r"]:
		if rig.find_bone(bone) < 0:
			return false
	# Only the body and ten original nail/fold attachments can survive.
	if rig.get_child_count() != 12:
		return false
	for side in ["l", "r"]:
		for toe in ["big", "index", "middle", "ring", "little"]:
			var bone: String = toe + "toe_02_" + side
			var socket := rig.get_node_or_null(bone) as BoneAttachment3D
			if not socket or socket.bone_name != bone or socket.get_child_count() != 1:
				return false
			var nail := socket.get_child(0) as MeshInstance3D
			if not nail or not nail.mesh is ArrayMesh or nail.get_child_count() != 0 \
					or nail.mesh.get_surface_count() != 2 or nail.mesh.surface_get_name(0) != "Nail enamel" \
					or nail.mesh.surface_get_name(1) != "Nail folds":
				return false
	return true

enum Region { ARM, ABOVE, CLOTH, BARE }

var _p: PackedVector3Array
var _n: PackedVector3Array
var _uv: PackedVector2Array
var _uv2: PackedVector2Array
var _tangent: PackedFloat32Array
var _bones: PackedInt32Array
var _weights: PackedFloat32Array
var _region := PackedByteArray()
var _hem := PackedFloat32Array()
var _cuts := {}
var _cloth := PackedInt32Array()
var _bare := PackedInt32Array()
var _waist: Plane
var _center: Vector3
var _pelvis: Transform3D
var _cap: int

# Pelvis rest axes are up, back, right. Positive values are inside the suit.
func _opening(i: int, top: float, arms: int) -> float:
	var q := _pelvis * _p[i]
	if q.x < -0.16:
		return q.x + 0.14
	var front := 0.048 + 0.105 * pow(1.0 - smoothstep(0.0, 0.242, top), 1.5)
	var back := 0.018 + 0.093 * pow(1.0 - smoothstep(0.035, 0.175, top), 2.0)
	var panel := lerpf(back, front, smoothstep(-0.087, 0.095, -q.y)) - absf(q.z)
	# The bent thigh crosses the midline in this export. End the gusset on
	# the pelvis side of the fold, not on the far side of the raised thigh.
	var trunk := 0.0
	for k in range(4 * i, 4 * i + 4):
		if _bones[k] < arms:
			trunk += _weights[k]
	panel = minf(panel, minf(q.x + 0.14, (trunk - 0.23) * 0.095))
	# Round the intersection with the continuous high hip band.
	var band := 0.030 - top
	var blend := maxf(0.030 - absf(panel - band), 0.0)
	return maxf(panel, band) + blend * blend / 0.120

func _cut(rig: Skeleton3D, arrays: Array, skin: Material) -> ArrayMesh:
	for channel in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_TANGENT, Mesh.ARRAY_TEX_UV,
			Mesh.ARRAY_TEX_UV2, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_INDEX]:
		if arrays[channel] == null:
			return null
	_p = arrays[Mesh.ARRAY_VERTEX]
	_n = arrays[Mesh.ARRAY_NORMAL]
	_tangent = arrays[Mesh.ARRAY_TANGENT]
	_uv = arrays[Mesh.ARRAY_TEX_UV]
	_uv2 = arrays[Mesh.ARRAY_TEX_UV2]
	_bones = arrays[Mesh.ARRAY_BONES]
	_weights = arrays[Mesh.ARRAY_WEIGHTS]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	if _bones.size() != 4 * _p.size() or _weights.size() != _bones.size():
		return null

	var spine := rig.find_bone("spine_02")
	var waist := rig.get_bone_global_rest(spine)
	_center = waist.origin + waist.basis.x * 0.045
	_waist = Plane(waist.basis.x.normalized(), _center)
	_pelvis = rig.get_bone_global_rest(rig.find_bone("pelvis")).affine_inverse()

	# The hands hang below the waist. Bind indices on this export are ordered
	# by branch, and each vertex's strongest influence is first.
	var arms := rig.find_bone("clavicle_l")
	var legs := rig.find_bone("thigh_r")
	_hem.resize(_p.size())
	for i in _p.size():
		var bone := _bones[4 * i]
		var top := -_waist.distance_to(_p[i])
		if bone >= arms and bone < legs:
			_region.append(Region.ARM)
		elif top < 0:
			_region.append(Region.ABOVE)
		else:
			_hem[i] = _opening(i, top, arms)
			_region.append(Region.BARE if _hem[i] < 0 else Region.CLOTH)

	_cap = _p.size()
	_hem.append(0.030)
	_p.append(_center - _waist.normal * 0.004)
	_n.append(_waist.normal)
	_bones.append_array(PackedInt32Array([spine, 0, 0, 0]))
	_weights.append_array(PackedFloat32Array([1, 0, 0, 0]))
	for t in range(0, indices.size(), 3):
		var a := indices[t]
		var b := indices[t + 1]
		var c := indices[t + 2]
		if _region[a] == Region.ARM or _region[b] == Region.ARM or _region[c] == Region.ARM:
			continue
		if _region[a] == _region[b] and _region[b] == _region[c]:
			if _region[a] == Region.CLOTH:
				_tri(_cloth, a, b, c)
			elif _region[a] == Region.BARE:
				_tri(_bare, a, b, c)
		elif (_region[a] == Region.ABOVE or _region[b] == Region.ABOVE or _region[c] == Region.ABOVE) \
				and (_region[a] == Region.BARE or _region[b] == Region.BARE or _region[c] == Region.BARE):
			return null
		elif _region[b] == _region[c]:
			_split(a, b, c)
		elif _region[c] == _region[a]:
			_split(b, c, a)
		else:
			_split(c, a, b)
	if _bare.is_empty() or not _cloth.has(_cap):
		return null

	var mesh := ArrayMesh.new()
	var knit := ShaderMaterial.new()
	knit.shader = preload("res://scripts/leg_mesh.gdshader")
	_surface(mesh, _bare, skin, false)
	_surface(mesh, _cloth, knit, true)
	return mesh

static func _tri(faces: PackedInt32Array, a: int, b: int, c: int) -> void:
	faces.append(a)
	faces.append(b)
	faces.append(c)

# A is the lone vertex on its side of the cut. Preserve triangle winding
# on both halves; join the two surfaces with a turned edge, not an overlay.
func _split(a: int, b: int, c: int) -> void:
	var ab := _crossing(a, b)
	var ac := _crossing(a, c)
	var single := _region[a] == Region.CLOTH
	var waist := _region[a] == Region.ABOVE or _region[b] == Region.ABOVE
	if single or not waist:
		_tri(_cloth if single else _bare, a, ab, ac)
	if not single or not waist:
		var pair := _bare if single else _cloth
		_tri(pair, ab, b, c)
		_tri(pair, ab, c, ac)
	var u := ab if single else ac
	var v := ac if single else ab
	_tri(_cloth, v, u, u + 1)
	_tri(_cloth, v, u + 1, v + 1)
	if waist:
		_tri(_cloth, v + 1, u + 1, _cap)
	else:
		var outward := (_p[u] - _p[v]).cross(_n[u] + _n[v]).normalized()
		_n[u + 1] += outward
		_n[v + 1] += outward

# Cut from the cloth side every time, including at duplicated UV seams.
# Each intersection has a matching inner lip with identical skin weights.
func _crossing(a: int, b: int) -> int:
	if _region[a] != Region.CLOTH:
		return _crossing(b, a)
	var key := Vector2i(a, b)
	if _cuts.has(key):
		return _cuts[key]
	var waist := _region[b] == Region.ABOVE
	var da := -_waist.distance_to(_p[a]) if waist else _hem[a]
	var db := -_waist.distance_to(_p[b]) if waist else _hem[b]
	var t := da / (da - db)
	var i := _p.size()
	_cuts[key] = i
	var point := _p[a].lerp(_p[b], t)
	var normal := _n[a].lerp(_n[b], t).normalized()
	_p.append(point)
	_n.append(normal.slide(_waist.normal).normalized() if waist else normal)
	_p.append(point - _n[i] * 0.004 if waist else point)
	_n.append(_waist.normal if waist else Vector3.ZERO)
	_hem.append(0.030 if waist else 0.0)
	_hem.append(_hem[i])
	_uv.resize(i + 1)
	_uv2.resize(i + 1)
	_uv[i] = _uv[a].lerp(_uv[b], t)
	_uv2[i] = _uv2[a].lerp(_uv2[b], t)
	_tangent.resize(4 * (i + 1))
	var blend := {}
	for j in 4:
		_tangent[4 * i + j] = lerpf(_tangent[4 * a + j], _tangent[4 * b + j], t)
		for k in [a, b]:
			var bone := _bones[4 * k + j]
			blend[bone] = blend.get(bone, 0.0) + _weights[4 * k + j] * (t if k == b else 1.0 - t)
	var ids := blend.keys()
	ids.sort_custom(func(x, y): return blend[x] > blend[y])
	var total := 0.0
	for j in mini(ids.size(), 4):
		total += blend[ids[j]]
	for lip in 2:
		for j in 4:
			_bones.append(ids[j] if j < ids.size() else 0)
			_weights.append(blend[ids[j]] / total if j < ids.size() else 0.0)
	return i

# Compact each surface independently. No unused vertices from the original
# upper body, nor any skin triangles hidden underneath the garment.
func _surface(mesh: ArrayMesh, faces: PackedInt32Array, material: Material, cloth: bool) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	var remap := {}
	for i in faces:
		if not remap.has(i):
			remap[i] = remap.size()
			st.set_bones(_bones.slice(4 * i, 4 * i + 4))
			st.set_weights(_weights.slice(4 * i, 4 * i + 4))
			if cloth:
				st.set_normal(_n[i].normalized())
				_fabric(st, i)
			else:
				st.set_normal(_n[i])
				# Blend away the export's baked shorts in rest space, not world height.
				st.set_color(Color(1, 1, 1, smoothstep(-0.34, -0.20, (_pelvis * _p[i]).x)))
				st.set_uv(_uv[i])
				st.set_uv2(_uv2[i])
				st.set_tangent(Plane(_tangent[4*i], _tangent[4*i+1], _tangent[4*i+2], _tangent[4*i+3]))
				st.add_vertex(_p[i])
		st.add_index(remap[i])
	st.commit(mesh)
	mesh.surface_set_name(mesh.get_surface_count() - 1, "Swim briefs" if cloth else "Legs and feet")

func _fabric(st: SurfaceTool, i: int) -> void:
	var point := _p[i]
	var q := _pelvis * point
	var top := maxf(-_waist.distance_to(point), 0.0)
	st.set_uv(Vector2(-q.z, -q.y))
	st.set_uv2(Vector2(top, _hem[i]))
	# Keep the cap and inner returns fixed. Thin the fabric in the leg fold.
	if i < _cap or (i - _cap) % 2 != 0:
		var binding := 1.0 - smoothstep(0.0, 0.012, minf(_hem[i], top))
		var thickness := lerpf(0.0005, 0.0016, smoothstep(-0.095, -0.025, q.x))
		point += _n[i] * thickness * (1.0 + 0.60 * binding)
	st.add_vertex(point)
