extends RefCounted

# Sculpt in millimetres relative to Head (1545 mm). +Z faces forward, +X is left.
const SKIN := Color("ffdbbe")
const INK := Color("211c29")
const ROOT := Color("101625")
const BLUE := Color("202f46")
const STEEL := Color("344d68")
const GOLD := Color("ffca66")
const CORD := Color("f37032")
const JADE := Color("24b890")

# Horizontal sections: height, half-width, back and front. The chin sits
# forward of the neck; the cheek and temple share a nearly vertical tangent.
const FACE := [
	Vector4(-45, 0, 72, 72), Vector4(-42, 22, 49, 91),
	Vector4(-34, 43, 24, 99), Vector4(-19, 66, -7, 104),
	Vector4(-5, 81, -37, 107), Vector4(7, 91, -56, 108),
	Vector4(15, 96, -67, 108), Vector4(20, 99, -74, 109),
	Vector4(25, 101, -80, 110), Vector4(33, 104, -86, 111),
	Vector4(44, 107, -93, 111), Vector4(56, 108, -98, 110),
	Vector4(70, 109, -102, 110), Vector4(88, 110, -104, 112),
	Vector4(108, 111, -104, 111), Vector4(133, 109, -100, 105),
	Vector4(156, 101, -92, 94), Vector4(182, 83, -73, 76),
	Vector4(201, 55, -48, 50), Vector4(211, 0, 0, 0),
]

# Batch the small details by shading, not by individual strand or brush stroke.
class Part:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func put(p: Vector3, normal: Vector3, color: Color) -> void:
		points.append(p * 0.001)
		normals.append(normal)
		colors.append(color)

	func triangle(a: int, b: int, c: int) -> void:
		var cross := (points[b] - points[a]).cross(points[c] - points[a])
		if cross.length_squared() < 1e-22:
			return
		# Clockwise fronts, including mirrored strokes and collapsed end rings.
		indices.append(a)
		if cross.dot(normals[a] + normals[b] + normals[c]) > 0.0:
			indices.append(c)
			indices.append(b)
		else:
			indices.append(b)
			indices.append(c)

	func join_rows(count: int, closed := true) -> void:
		var start := points.size() - 2 * count
		for i in range(count if closed else count - 1):
			var a := start + i
			var b := start + (i + 1) % count
			triangle(a, b, a + count)
			triangle(b, b + count, a + count)

	func attach(parent: Node3D, label: String, unlit := false) -> void:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var material := StandardMaterial3D.new()
		material.vertex_color_use_as_albedo = true
		material.vertex_color_is_srgb = true
		material.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		material.roughness = 0.88
		if unlit:
			material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mesh.surface_set_material(0, material)
		var display := MeshInstance3D.new()
		display.name = label
		display.mesh = mesh
		if unlit:
			display.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(display)

static func build(skeleton: Skeleton3D, portrait: Node3D = null) -> void:
	if skeleton == null or skeleton.find_bone(&"Head") < 0:
		push_warning("Anime head requires a Head bone.")
		return
	if skeleton.has_node(^"AnimeHead"):
		return
	var mount := BoneAttachment3D.new()
	mount.name = "AnimeHead"
	mount.bone_name = &"Head"
	skeleton.add_child(mount)
	var hair := Part.new()
	var trim := Part.new()
	_haircut(hair)
	_topknot(hair, trim)
	if portrait:
		# The independent portrait is one unit high with the chin at zero.
		portrait.name = "HumanoitPortrait"
		portrait.transform = Transform3D(Basis.from_scale(Vector3(0.272, 0.256, 0.245)),
			Vector3(0, -0.045, 0.002))
		mount.add_child(portrait)
		for i in hair.colors.size():
			var highlight := smoothstep(ROOT.b, STEEL.b, hair.colors[i].b)
			var tip := 1.0 - smoothstep(0.045, 0.23, hair.points[i].y)
			hair.colors[i] = Color("4c3431").lerp(Color("ebd5c0"), minf(1.0, highlight + 0.55 * tip))
		hair.attach(mount, "HoneyLocks")
	else:
		var skin := Part.new()
		var ink := Part.new()
		_sculpt_face(skin)
		_expression(ink)
		for side in [-1, 1]:
			_ear(skin, trim, side)
			_eye(ink, side)
		skin.attach(mount, "Face")
		ink.attach(mount, "Expression", true)
		hair.attach(mount, "IndigoLocks")
	trim.attach(mount, "CordAndJade")

static func _nose(x: float, y: float) -> float:
	var bridge := smoothstep(14.0, 24.0, y) * (1.0 - smoothstep(23.0, 75.0, y))
	return 15.0 * bridge * exp(-x * x / 94.0)

static func _section(ring: Vector4, angle: float) -> Vector3:
	var x := ring.y * sin(angle)
	var z := lerpf(ring.z, ring.w, 0.5 + 0.5 * cos(angle))
	if cos(angle) > 0.0:
		z += _nose(x, ring.x)
	return Vector3(x, ring.x, z)

static func _sculpt_face(skin: Part) -> void:
	const SIDES := 112
	for row in FACE.size():
		var ring: Vector4 = FACE[row]
		for i in SIDES:
			var a := TAU * i / SIDES
			var p := _section(ring, a)
			var up := _section(FACE[mini(row + 1, FACE.size() - 1)], a) - _section(FACE[maxi(row - 1, 0)], a)
			var across := _section(ring, a + 0.01) - _section(ring, a - 0.01)
			var n := across.cross(up).normalized()
			if ring.y == 0:
				n = Vector3.DOWN if row == 0 else Vector3.UP
			var cheek := Vector2(absf(p.x) - 61.0, p.y - 39.0)
			var blush := exp(-cheek.length_squared() / 480.0) * maxf(cos(a), 0.0)
			var color := SKIN.lerp(Color("ff997c"), 0.52 * blush)
			if p.y < -19:
				color = color.lerp(Color("dc8f75"), 0.28)
			skin.put(p, n, color)
		if row > 0:
			skin.join_rows(SIDES)

# Project ink onto the same facial sections instead of floating flat cards
# in front of the face. Each paint layer has a small, fixed depth offset.
static func _paint(ink: Part, x: float, y: float, lift: float, color: Color) -> void:
	for i in range(1, FACE.size()):
		var hi: Vector4 = FACE[i]
		if hi.x < y:
			continue
		var lo: Vector4 = FACE[i - 1]
		var ring := lo.lerp(hi, inverse_lerp(lo.x, hi.x, y))
		var angle := asin(clampf(x / ring.y, -1.0, 1.0))
		var p := _section(ring, angle)
		p.z += lift
		ink.put(p, Vector3.BACK, color)
		return

# Each sample is (x, y, half-thickness).
static func _stroke(ink: Part, path: Array, color: Color, lift: float, side := 1) -> void:
	for i in path.size():
		var p: Vector3 = path[i]
		_paint(ink, p.x * side, p.y - p.z, lift, color)
		_paint(ink, p.x * side, p.y + p.z, lift, color)
		if i > 0:
			ink.join_rows(2, false)

static func _expression(ink: Part) -> void:
	_stroke(ink, [Vector3(-22, -2, 0), Vector3(-15, -3, 1.2), Vector3(-5, -3.6, 1.4),
		Vector3(4, -3.4, 1.2), Vector3(14, -2.6, 1.4), Vector3(22, 0, 0)], Color("7e3d42"), 1.0)
	_stroke(ink, [Vector3(-10, -9, 0), Vector3(1, -9.8, 1.4), Vector3(10, -8, 0)],
		Color("df927a"), 1.0)
	for side in [-1, 1]:
		_stroke(ink, [Vector3(3, 18, 0), Vector3(7, 18.7, 1), Vector3(11, 20, 0)],
			Color("b26450"), 1.6, side)

static func _oval(ink: Part, center: Vector2, radii: Vector2, lift: float, top: Color, bottom: Color) -> void:
	const STEPS := 16
	for i in range(STEPS + 1):
		var a := PI * i / STEPS
		var dx := radii.x * sin(a)
		var y := center.y + radii.y * cos(a)
		var color := top.lerp(bottom, 0.5 - 0.5 * cos(a))
		_paint(ink, center.x - dx, y, lift, color)
		_paint(ink, center.x, y, lift, color)
		_paint(ink, center.x + dx, y, lift, color)
		if i > 0:
			ink.join_rows(3, false)

static func _eye(ink: Part, side: int) -> void:
	# Tapered corners and a shallow shadow cast by the upper lid.
	for i in range(25):
		var u := i / 24.0
		var x := side * lerpf(18.0, 76.0, u)
		var arch := pow(maxf(sin(PI * u), 0.0), 0.76)
		var base := 63.0 + 6.0 * u
		var low := base - 10.5 * arch
		var high := base + 14.0 * arch
		_paint(ink, x, low, 1.0, Color("fff6e9"))
		_paint(ink, x, lerpf(low, high, 0.75), 1.0, Color("fffdfa"))
		_paint(ink, x, high, 1.0, Color("b9b1b6"))
		if i > 0:
			ink.join_rows(3, false)
	var iris := Vector2(side * 45.0, 68)
	_oval(ink, iris, Vector2(12.4, 12.6), 2.2, INK, Color("0b3b3c"))
	_oval(ink, iris, Vector2(10.3, 10.8), 2.9, Color("0a343a"), Color("58ec9d"))
	_oval(ink, iris + Vector2(0, 1), Vector2(5.6, 8), 3.5, INK, Color("0f3935"))
	_oval(ink, iris + Vector2(-4.7, 4.3), Vector2(3.1, 3.1), 4.0, Color.WHITE, Color.WHITE)
	_oval(ink, iris + Vector2(5.2, -5.4), Vector2(1.7, 1.4), 4.0, Color("edffbb"), Color("99ffdf"))
	_stroke(ink, [Vector3(17, 63, 0), Vector3(24, 70, 1.4), Vector3(34, 76, 2.0),
		Vector3(45, 79.4, 2.5), Vector3(55, 79.8, 2.7), Vector3(66, 77, 3.0),
		Vector3(74, 72, 2.8), Vector3(82, 75, 0)], INK, 4.4, side)
	_stroke(ink, [Vector3(47, 55.5, 0), Vector3(58, 57.5, 0.9),
		Vector3(68, 62, 1.4), Vector3(76, 70, 0.5)], Color("623b3b"), 1.7, side)
	_stroke(ink, [Vector3(18, 91, 0), Vector3(25, 92, 3.1), Vector3(44, 98, 3.9),
		Vector3(59, 101, 3.0), Vector3(71, 99, 1.7), Vector3(80, 95, 0)], INK, 1.6, side)

static func _haircut(hair: Part) -> void:
	const SIDES := 56
	const CAP := [
		Vector4(118, 121, -126, 118), Vector4(144, 119, -122, 114),
		Vector4(168, 110, -111, 106), Vector4(189, 95, -95, 92),
		Vector4(207, 74, -77, 69), Vector4(220, 51, -56, 45),
		Vector4(227, 29, -34, 21), Vector4(230, 0, -8, -8),
	]
	# Turn the lower rim into the skull, low at the nape and high at the brow.
	for row in range(-2, CAP.size()):
		for j in SIDES:
			var a := TAU * j / SIDES
			var front := smoothstep(-0.45, 0.94, cos(a))
			var radial := Vector3(sin(a), 0, cos(a))
			var p: Vector3
			if row < 0:
				var line := 19.0 + 90.0 * front
				var r := 65.0 + 38.0 * front if row == -2 else 114.0 + front
				p = radial * r + Vector3.UP * (line if row == -2 else lerpf(line, 118, 0.36))
			else:
				p = _section(CAP[row], a)
			var n := Vector3(p.x, (p.y - 111.0) * 1.08, p.z + 4.0).normalized()
			var tint := ROOT.lerp(BLUE, smoothstep(80.0, 222.0, p.y))
			hair.put(p, n, tint)
		if row > -2:
			hair.join_rows(SIDES)

	# A broken line of short locks behind the ears. Upper layers sweep back
	# across them toward the binding rather than hanging down onto the collar.
	for i in range(11):
		var a := PI + (i - 5) * 0.278
		var radial := Vector3(sin(a), 0, cos(a))
		var across := Vector3(cos(a), 0, -sin(a))
		var tip := 4.0 + 8.0 * (i % 3) + absf(i - 5.0) * 3.0
		_lock(hair, radial * 89 + Vector3.UP * 164, radial * 145 + Vector3.UP * 125,
			radial * 121 + Vector3.UP * 49, radial * 106 + Vector3.UP * tip + across * 10,
			across, 23, BLUE if i % 2 == 0 else Color("19263a"))
	for s in [-1, 1]:
		for i in range(3):
			_lock(hair, Vector3(s * 89, 116 + 29 * i, 34), Vector3(s * 154, 42 + 49 * i, -34),
				Vector3(s * 80, 58 + 43 * i, -146), Vector3(12, 147 + i * 6, -123),
				Vector3.UP, 23, BLUE if i != 1 else Color("293d56"))
		var width_axis := Vector3(0.45, 0, -s * 0.89)
		_lock(hair, Vector3(s * 49, 202, 14), Vector3(s * 124, 201, 24),
			Vector3(s * 135, 126, 11), Vector3(s * 126, 76, -25), width_axis, 26, BLUE)
		_lock(hair, Vector3(s * 43, 190, 42), Vector3(s * 104, 181, 67),
			Vector3(s * 126, 104, 43), Vector3(s * 94, 16 + s * 7, 61), width_axis, 21, BLUE)
		_lock(hair, Vector3(s * 52, 186, 52), Vector3(s * 109, 173, 66),
			Vector3(s * 111, 101, 69), Vector3(s * 84, 47 - s * 10, 74), width_axis, 14, STEEL)

	# Asymmetric part. The longest point falls between the brows.
	var part := Vector3(-32, 202, 46)
	_lock(hair, part, Vector3(-90, 212, 62), Vector3(-114, 135, 66),
		Vector3(-105, 72, 57), Vector3(1, 0, 0.66), 27, BLUE)
	_lock(hair, part, Vector3(-69, 194, 107), Vector3(-56, 127, 116),
		Vector3(-86, 79, 89), Vector3(1, 0, 0.55), 25, BLUE)
	_lock(hair, part, Vector3(-52, 183, 119), Vector3(-26, 124, 129),
		Vector3(-58, 102, 113), Vector3.RIGHT, 16, Color("2d4059"))
	_lock(hair, part, Vector3(53, 237, 46), Vector3(119, 160, 74),
		Vector3(117, 96, 51), Vector3(0.55, 0, -1), 28, BLUE)
	_lock(hair, part, Vector3(62, 212, 87), Vector3(78, 148, 105),
		Vector3(96, 63, 78), Vector3(1, 0, -0.75), 27, BLUE)
	_lock(hair, part, Vector3(33, 191, 129), Vector3(31, 121, 122),
		Vector3(78, 91, 98), Vector3(1, 0, -0.35), 29, Color("293b53"))
	_lock(hair, part, Vector3(3, 193, 124), Vector3(-29, 130, 143),
		Vector3(12, 71, 121), Vector3.RIGHT, 23, BLUE)
	_lock(hair, part, Vector3(13, 186, 126), Vector3(-1, 120, 143),
		Vector3(34, 103, 118), Vector3.RIGHT, 12, STEEL)

# Sweep a lenticular section. Project the broad axis into the tangent plane
# so a change of direction doesn't twist the ridge or the painted highlight.
static func _lock(hair: Part, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		axis: Vector3, width: float, tint: Color) -> void:
	const STEPS := 12
	const SIDES := 10
	for i in range(STEPS + 1):
		var t := float(i) / STEPS
		var center := a.bezier_interpolate(b, c, d, t)
		var tangent := a.bezier_derivative(b, c, d, t).normalized()
		var ridge := tangent.cross(axis).normalized()
		var across := ridge.cross(tangent)
		var radius := width * pow(maxf(0.0, sin(PI * t)), 0.7) * (1.25 - 0.65 * t)
		for j in SIDES:
			var angle := TAU * j / SIDES
			var edge := across * cos(angle)
			var crest := ridge * sin(angle)
			var p := center + (edge + 0.47 * crest) * radius
			var n := (0.47 * edge + crest).normalized()
			var band := absf(sin(angle))
			var color := ROOT.lerp(tint, band * (1.0 - 0.7 * t * t))
			if i == 5 + j % 2 and band > 0.55:
				color = color.lerp(Color("7598b0"), 0.26 * band)
			hair.put(p, n, color)
		if i > 0:
			hair.join_rows(SIDES)

static func _topknot(hair: Part, trim: Part) -> void:
	var tie := Vector3(12, 154, -125)
	var axis := Vector3(0.28, 0.86, -0.43).normalized()
	_ball(hair, tie, Vector3(22, 24, 20), ROOT)
	# A short folded tail, kicked out to the character's left, above the sword.
	_lock(hair, tie, Vector3(13, 195, -150), Vector3(48, 222, -134),
		Vector3(91, 196, -109), Vector3.RIGHT, 25, BLUE)
	_lock(hair, tie, Vector3(25, 201, -146), Vector3(85, 210, -132),
		Vector3(107, 167, -99), Vector3(1, -1, 0), 20, STEEL)
	_lock(hair, tie, Vector3(28, 182, -153), Vector3(69, 193, -153),
		Vector3(93, 152, -120), Vector3(0.5, -1, 0), 17, BLUE)
	_lock(hair, tie, Vector3(2, 183, -143), Vector3(12, 208, -128),
		Vector3(-15, 219, -97), Vector3.RIGHT, 12, BLUE)
	_ring(trim, tie - axis * 5, axis, 22, 5.5, CORD)
	_ring(trim, tie + axis * 5, axis, 23, 5.5, CORD)
	_ring(trim, tie, axis, 26, 2.0, GOLD)
	var knot := tie + Vector3(-15, -6, -21)
	_ball(trim, knot, Vector3(9, 8, 7), GOLD)
	for i in range(2):
		var end := knot + Vector3(-32 + 22 * i, -34 - 15 * i, 13)
		_lock(trim, knot + Vector3.UP * 5, knot + Vector3(-18, -12, -4),
			end + Vector3(6, 9, -4), end, Vector3.RIGHT, 5, CORD)
		_ball(trim, end, Vector3(4.5, 6, 4.5), GOLD)

static func _ear(skin: Part, trim: Part, side: int) -> void:
	var ear := Vector3(side * 106, 45, 6)
	_ball(skin, ear, Vector3(17, 29, 14), Color("ffccab"))
	_ball(skin, ear + Vector3(side * 6, 3, 6), Vector3(11, 18, 9), Color("da896e"))
	_ball(skin, ear + Vector3(side * 3, -2, 11), Vector3(6, 10, 6), SKIN)
	var stud := ear + Vector3(side * 9, -21, 7)
	_ball(trim, stud, Vector3(7, 7, 6), GOLD)
	_ball(trim, stud + Vector3(side * 2, 0, 4), Vector3(4, 4, 3), JADE)
	if side == 1:
		_ring(trim, stud + Vector3(0, -9, 0), Vector3(0.55, 0, 1).normalized(), 8, 1.8, GOLD)
		_ball(trim, stud + Vector3(0, -18, 0), Vector3(5, 4, 5), GOLD)
		_ball(trim, stud + Vector3(0, -29, 0), Vector3(6, 13, 5), JADE)
		_ball(trim, stud + Vector3(0, -41, 0), Vector3(3, 3, 3), GOLD)

static func _ball(part: Part, center: Vector3, radii: Vector3, color: Color) -> void:
	const SIDES := 16
	for i in range(11):
		var angle := PI * i / 10.0
		for j in SIDES:
			var a := TAU * j / SIDES
			var unit := Vector3(sin(angle) * sin(a), cos(angle), sin(angle) * cos(a))
			var tint := color.darkened(0.24 * (1.0 - unit.y) * 0.5)
			part.put(center + radii * unit, (unit / radii).normalized(), tint)
		if i > 0:
			part.join_rows(SIDES)

static func _ring(part: Part, center: Vector3, axis: Vector3, radius: float, tube: float, color: Color) -> void:
	const SIDES := 8
	var u := axis.cross(Vector3.RIGHT).normalized()
	var v := axis.cross(u)
	for i in range(29):
		var a := TAU * i / 28.0
		var radial := u * cos(a) + v * sin(a)
		for j in SIDES:
			var b := TAU * j / SIDES
			var n := radial * cos(b) + axis * sin(b)
			part.put(center + radial * radius + n * tube, n, color)
		if i > 0:
			part.join_rows(SIDES)
