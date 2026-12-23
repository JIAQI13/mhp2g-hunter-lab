extends RefCounted

const INK := Color("192439")
const BLUE := Color("293b54")
const JADE := Color("158478")
const PINE := Color("0c5055")
const LINEN := Color("ffedc7")
const SAND := Color("d7ae79")
const ORANGE := Color("eb622f")
const GOLD := Color("ffbe52")
const BRASS := Color("b56b31")
const HIDE := Color("322634")
const WELT := Color("654039")
const SOLE := Color("151724")
const SKIN := Color("ffdbbe")


static func build(skeleton: Skeleton3D) -> void:
	var tailor := Tailor.new(skeleton)
	tailor.jacket()
	tailor.mantle()
	tailor.belt()
	for side in [1, -1]:
		tailor.arm(side)
		tailor.leg(side)
	tailor.finish()


# Sections run from collar to hem, or proximal to distal on a limb. Angle zero
# faces +Z; the same section can be shared by two differently coloured panels.
class Section:
	var center: Vector3
	var axis: Vector3
	var points := PackedVector3Array()
	var bind_pair: Vector3
	var bindings := PackedVector3Array()

	func pair_at(i: int) -> Vector3:
		return bind_pair if bindings.is_empty() else bindings[i]

	func _init(at: Vector3, rx: float, rz: float, pair: Vector3,
			along := Vector3.DOWN, count := 24) -> void:
		center = at
		axis = along.normalized()
		bind_pair = pair
		var guide := Vector3.BACK if absf(axis.z) < 0.95 else Vector3.UP
		var across := guide.cross(axis).normalized()
		var front := axis.cross(across)
		for i in count:
			var a := TAU * i / count
			points.append(at + across * (rx * sin(a)) + front * (rz * cos(a)))


class Batch:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	var indices := PackedInt32Array()

	func vertex(p: Vector3, n: Vector3, tint: Color, pair: Vector3) -> void:
		vertices.append(p)
		normals.append(n)
		colors.append(tint)
		bones.append_array([int(pair.x), int(pair.y), 0, 0])
		weights.append_array([1.0 - pair.z, pair.z, 0.0, 0.0])

	func panel(rows: Array, tint: Color, first := 0, span := -1) -> void:
		var count: int = rows[0].points.size()
		if span < 0:
			span = count
		for i in rows.size():
			var row: Section = rows[i]
			var above: Section = rows[maxi(0, i - 1)]
			var below: Section = rows[mini(rows.size() - 1, i + 1)]
			for j in range(span + 1):
				var k := posmod(j + first, count)
				var lateral := row.points[(k + 1) % count] - row.points[(k + count - 1) % count]
				var lengthwise := below.points[k] - above.points[k]
				var n := lengthwise.cross(lateral).normalized()
				var v := vertices.size()
				vertex(row.points[k], n, tint, row.pair_at(k))
				if i > 0 and j > 0:
					var a := v - span - 2
					indices.append_array([a, a + 1, v - 1, v - 1, a + 1, v])

	func cap(row: Section, tint: Color, top: bool) -> void:
		var normal := -row.axis if top else row.axis
		var start := vertices.size()
		vertex(row.center, normal, tint, row.bind_pair)
		for i in row.points.size():
			vertex(row.points[i], normal, tint, row.pair_at(i))
		for j in row.points.size():
			var a := start + 1 + j
			var b := start + 1 + (j + 1) % row.points.size()
			if top:
				indices.append_array([start, b, a])
			else:
				indices.append_array([start, a, b])

	func solid(rows: Array, tint: Color) -> void:
		panel(rows, tint)
		cap(rows.front(), tint, true)
		cap(rows.back(), tint, false)

	func bake(mesh: ArrayMesh, label: String, roughness: float, metal := 0.0) -> void:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_BONES] = bones
		arrays[Mesh.ARRAY_WEIGHTS] = weights
		arrays[Mesh.ARRAY_INDEX] = indices
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
		# Leave headroom for the practice field's key light and tier flashes.
		if roughness > 0.8:
			mat.albedo_color = Color("989898")
			mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		mat.roughness = roughness
		mat.metallic = metal
		var surface := mesh.get_surface_count()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(surface, mat)
		mesh.surface_set_name(surface, label)


class Tailor:
	var rig: Skeleton3D
	var rest := PackedVector3Array()
	var skin := Skin.new()
	var cloth := Batch.new()
	var leather := Batch.new()
	var hardware := Batch.new()
	var hips: int
	var spine: int
	var chest: int
	var upper: int
	var neck: int

	func _init(skeleton: Skeleton3D) -> void:
		rig = skeleton
		for i in rig.get_bone_count():
			var frame := rig.get_bone_global_rest(i)
			rest.append(frame.origin)
			skin.add_bind(i, frame.affine_inverse())
		hips = rig.find_bone("Hips")
		spine = rig.find_bone("Spine")
		chest = rig.find_bone("Chest")
		upper = rig.find_bone("UpperChest")
		neck = rig.find_bone("Neck")

	func finish() -> void:
		var mesh := ArrayMesh.new()
		cloth.bake(mesh, "Twill", 0.94)
		leather.bake(mesh, "Leather", 0.57)
		hardware.bake(mesh, "Enamel and brass", 0.32, 0.35)
		var display := MeshInstance3D.new()
		display.name = "AnimeOutfit"
		display.mesh = mesh
		display.skin = skin
		display.skeleton = NodePath("..")
		rig.add_child(display)

	# Pair stores two bind indices and the second influence's share.
	func bind(bone: int, other := 0, weight := 0.0) -> Vector3:
		return Vector3(bone, other, weight)

	func band(batch: Batch, at: Vector3, axis: Vector3, pair: Vector3, tint: Color,
			rx: float, rz: float, width: float) -> void:
		var half := axis * (0.5 * width)
		var lip := minf(0.003, width * 0.24)
		batch.solid([
			Section.new(at - half, rx - lip, rz - lip, pair, axis),
			Section.new(at - half + axis * lip, rx, rz, pair, axis),
			Section.new(at + half - axis * lip, rx, rz, pair, axis),
			Section.new(at + half, rx - lip, rz - lip, pair, axis)
		], tint)

	# Faceted kite clasp, set into a raised brass bezel.
	func clasp(at: Vector3, normal: Vector3, pair: Vector3, size: float, enamel: Color) -> void:
		var d := -normal.normalized()
		var r := size
		hardware.solid([
			Section.new(at - d * 0.005, r * 0.82, r, pair, d, 4),
			Section.new(at, r, r * 1.22, pair, d, 4),
			Section.new(at + d * 0.009, r, r * 1.22, pair, d, 4)
		], GOLD)
		hardware.solid([
			Section.new(at - d * 0.009, r * 0.40, r * 0.50, pair, d, 4),
			Section.new(at - d * 0.004, r * 0.66, r * 0.80, pair, d, 4)
		], enamel)

	# Move the seams with the cut of the lapel. The first two edges after
	# the shirt form a slightly raised, narrow piping, not a decal.
	func coat_row(at: Vector3, rx: float, rz: float, pair: Vector3, opening: float,
			drop := 0.0) -> Section:
		var row := Section.new(at, rx, rz, pair, Vector3.DOWN, 32)
		var angles := [0.0, opening, opening + 0.045, opening + 0.23, opening + 0.44,
			opening + 0.50, 1.30, 1.45, PI / 2.0, 1.74, 1.93, 2.12, 2.31, 2.51, 2.72, 2.94, PI]
		for j in 32:
			var k := mini(j, 32 - j)
			var a: float = angles[k] if j <= 16 else -angles[k]
			var ridge := 0.006 if k == 2 else 0.003 if k == 4 else 0.0
			var tail := 0.12 + 0.38 * absf(sin(a)) + 0.78 * maxf(0.0, -cos(a))
			if k == 16:
				tail = 0.14
			elif k <= 1:
				tail = 0.0
			row.points[j] = at + Vector3((rx + ridge) * sin(a), -drop * tail, (rz + ridge) * cos(a))
		return row

	func jacket() -> void:
		var n := rest[neck]
		var head := rig.find_bone("Head")
		cloth.solid([
			Section.new(rest[head] + Vector3.UP * 0.025, 0.050, 0.049, bind(head)),
			Section.new(n.lerp(rest[head], 0.65), 0.043, 0.046, bind(neck, head, 0.24)),
			Section.new(n, 0.048, 0.050, bind(neck)),
			Section.new(n + Vector3.DOWN * 0.066, 0.073, 0.071, bind(upper, neck, 0.25))
		], SKIN)
		var yoke := bind(upper)
		var waist := bind(hips, spine, 0.48)
		var rows := [
			coat_row(n + Vector3.UP * 0.015, 0.057, 0.060, bind(upper, neck, 0.32), 0.54),
			coat_row(n + Vector3.DOWN * 0.001, 0.153, 0.079, yoke, 0.56),
			coat_row(n + Vector3(0, -0.036, 0.006), 0.197, 0.105, yoke, 0.56),
			coat_row(rest[upper] + Vector3.BACK * 0.011, 0.184, 0.117, yoke, 0.49),
			coat_row(rest[upper].lerp(rest[chest], 0.68) + Vector3.BACK * 0.010,
				0.168, 0.115, bind(chest, upper, 0.35), 0.37),
			coat_row(rest[chest], 0.158, 0.104, bind(chest), 0.30),
			coat_row(rest[chest].lerp(rest[spine], 0.56), 0.139, 0.092, bind(spine, chest, 0.44), 0.21),
			coat_row(rest[spine] + Vector3.UP * 0.020, 0.138, 0.093, bind(spine), 0.16),
			coat_row(rest[spine] + Vector3.DOWN * 0.007, 0.148, 0.099, bind(spine), 0.15),
			coat_row(rest[hips] + Vector3.UP * 0.099, 0.141, 0.096, waist, 0.13),
			coat_row(rest[hips] + Vector3.UP * 0.067, 0.149, 0.100, bind(hips), 0.13)
		]
		cloth.panel(rows, LINEN, -1, 2)
		for side in [1, -1]:
			cloth.panel(rows, SAND, 1 if side > 0 else -2, 1)
			cloth.panel(rows, JADE, 2 if side > 0 else -4, 2)
			cloth.panel(rows, PINE, 4 if side > 0 else -5, 1)
			cloth.panel(rows, INK, 5 if side > 0 else -11, 6)
			cloth.panel(rows, BLUE, 11 if side > 0 else -15, 4)
		cloth.panel(rows, PINE, 15, 2)
		cloth.cap(rows.front(), INK, true)
		cloth.cap(rows.back(), INK, false)

		var p := rest[hips]
		var hem := [
			coat_row(p + Vector3.UP * 0.069, 0.149, 0.101, bind(hips), 0.16),
			coat_row(p + Vector3.UP * 0.018, 0.181, 0.122, bind(hips), 0.28, 0.023),
			coat_row(p + Vector3.UP * 0.007, 0.202, 0.142, bind(hips), 0.37, 0.090),
			coat_row(p, 0.206, 0.146, bind(hips), 0.38, 0.100),
			coat_row(p + Vector3.DOWN * 0.007, 0.207, 0.147, bind(hips), 0.38, 0.100),
			coat_row(p + Vector3.DOWN * 0.010, 0.201, 0.141, bind(hips), 0.38, 0.100)
		]
		cloth.panel(hem.slice(0, 4), INK, -2, 4)
		cloth.panel(hem.slice(0, 4), PINE, 2, 28)
		cloth.panel(hem.slice(3, 5), GOLD)
		cloth.panel(hem.slice(4), INK)
		cloth.cap(hem.back(), INK, false)

		# The seat extends underneath the split coat and overlaps both trouser roots.
		cloth.solid([
			Section.new(p + Vector3.UP * 0.088, 0.137, 0.093, bind(hips)),
			Section.new(p + Vector3.DOWN * 0.014, 0.177, 0.112, bind(hips)),
			Section.new(p + Vector3(0, -0.076, -0.009), 0.170, 0.113, bind(hips)),
			Section.new(p + Vector3(0, -0.110, -0.010), 0.121, 0.089, bind(hips)),
			Section.new(p + Vector3.DOWN * 0.137, 0.056, 0.049, bind(hips))
		], INK)

	func belt() -> void:
		var p := rest[hips]
		var ring := bind(hips)
		var waist := bind(hips, spine, 0.48)
		var rows := [
			Section.new(p + Vector3.UP * 0.111, 0.146, 0.099, waist),
			Section.new(p + Vector3.UP * 0.103, 0.152, 0.104, waist),
			Section.new(p + Vector3.UP * 0.082, 0.154, 0.106, bind(hips, spine, 0.21)),
			Section.new(p + Vector3.UP * 0.075, 0.154, 0.106, bind(hips, spine, 0.14)),
			Section.new(p + Vector3.UP * 0.038, 0.176, 0.120, ring),
			Section.new(p + Vector3.UP * 0.033, 0.171, 0.117, ring)
		]
		cloth.panel(rows.slice(0, 3), ORANGE)
		leather.panel(rows.slice(2, 4), WELT)
		leather.panel(rows.slice(3), HIDE)
		clasp(p + Vector3(0, 0.061, 0.117), Vector3.BACK, ring, 0.030, JADE)
		for side in [-1, 1]:
			var tab := p + Vector3(0.092 * side, 0.060, 0.094)
			band(leather, tab, Vector3.DOWN, ring, WELT, 0.012, 0.010, 0.050)
			clasp(tab + Vector3.BACK * 0.010, Vector3.BACK, ring, 0.007, BRASS)

	func cape_row(depth: float, inset := 0.0) -> Section:
		var at := rest[neck] + Vector3(0, 0.042 - depth * 0.117, 0.006)
		var pair := bind(upper, chest, 0.24 * depth * depth)
		var row := Section.new(at, 0.1, 0.1, pair, Vector3.DOWN, 40)
		var left := rig.find_bone("LeftUpperArm")
		var right := rig.find_bone("RightUpperArm")
		var spread := 1.0 - pow(1.0 - clampf(depth, 0.0, 1.0), 2.4)
		for i in 40:
			var angle := TAU * i / 40
			var x := sin(angle)
			var z := cos(angle)
			var back := maxf(-z, 0.0)
			var shoulder := smoothstep(0.52, 0.99, absf(x))
			var folds := cos(7.0 * angle + 0.35) * 0.006 * depth
			var rx := lerpf(0.085, 0.234 + 0.064 * depth, spread) + folds - inset
			var rz := lerpf(0.079, 0.146, lerpf(depth, spread, back)) + folds - inset
			var drape := 0.128 * pow(back, 4.0) + 0.027 * x + 0.023 * absf(x)
			drape = lerpf(drape, -0.117 + (0.066 + 0.010 * x) * depth * depth, shoulder)
			row.points[i] = at + Vector3(x * rx, -depth * drape, z * rz)
			if shoulder > 0.0:
				row.bindings.append(bind(upper, left if x > 0.0 else right,
					shoulder * smoothstep(0.18, 0.95, depth) * 0.87))
			else:
				row.bindings.append(pair)
		return row

	func scarf_row(y: float, rx: float, rz: float, roll: float) -> Section:
		var at := rest[neck] + Vector3.UP * y
		var row := Section.new(at, rx, rz, bind(upper, neck, 0.21), Vector3.DOWN, 32)
		for i in 32:
			var a := TAU * i / 32
			var drop := 0.024 * maxf(cos(a), 0.0) + 0.012 * sin(a + roll)
			row.points[i].y -= maxf(0.0, drop)
		return row

	func mantle() -> void:
		var cape := [cape_row(0.0), cape_row(0.23), cape_row(0.48), cape_row(0.75),
			cape_row(0.86), cape_row(0.91), cape_row(0.98), cape_row(1.0, 0.003),
			cape_row(0.99, 0.014), cape_row(0.60, 0.035), cape_row(0.0, 0.020)]
		cloth.panel(cape.slice(0, 5), JADE)
		cloth.panel(cape.slice(4, 6), GOLD)
		cloth.panel(cape.slice(5, 8), PINE)
		cloth.panel(cape.slice(7), INK)
		cloth.panel([cape.back(), cape.front()], PINE)
		var scarf := [
			scarf_row(0.050, 0.044, 0.042, -0.7),
			scarf_row(0.055, 0.075, 0.072, -0.7),
			scarf_row(0.051, 0.091, 0.086, -0.7),
			scarf_row(0.033, 0.102, 0.094, -0.4),
			scarf_row(0.025, 0.098, 0.094, 0.4),
			scarf_row(0.022, 0.109, 0.103, 0.5),
			scarf_row(0.009, 0.127, 0.117, 0.9),
			scarf_row(-0.012, 0.150, 0.140, 1.4),
			scarf_row(-0.021, 0.142, 0.132, 1.4),
			scarf_row(-0.028, 0.078, 0.074, 1.4)
		]
		cloth.panel(scarf.slice(0, 5), LINEN)
		cloth.panel(scarf.slice(4, 6), SAND)
		cloth.panel(scarf.slice(5, 9), LINEN)
		cloth.panel(scarf.slice(8), SAND)
		cloth.panel([scarf.back(), scarf.front()], SAND)
		var wrap: Section = scarf[7]
		var back: Section = cape[3]
		clasp(wrap.points[30] + Vector3.BACK * 0.004,
			Vector3(-0.4, 0, 0.92), wrap.pair_at(30), 0.023, ORANGE)
		clasp(back.points[20] + Vector3.FORWARD * 0.004,
			Vector3.FORWARD, back.pair_at(20), 0.037, PINE)

	func arm(side: int) -> void:
		var prefix := "Left" if side > 0 else "Right"
		var shoulder := rig.find_bone(prefix + "Shoulder")
		var arm_bone := rig.find_bone(prefix + "UpperArm")
		var fore := rig.find_bone(prefix + "LowerArm")
		var hand := rig.find_bone(prefix + "Hand")
		var a := rest[arm_bone]
		var b := rest[fore]
		var c := rest[hand]
		var u := (b - a).normalized()
		var v := (c - b).normalized()
		var outward := Vector3.BACK.cross(v).normalized() * side
		var sleeve := [
			Section.new(rest[shoulder].lerp(a, 0.43), 0.046, 0.049, bind(upper, shoulder, 0.56), u),
			Section.new(a - 0.036 * u + Vector3.DOWN * 0.033, 0.076, 0.074, bind(shoulder, arm_bone, 0.25), u),
			Section.new(a + Vector3.DOWN * 0.016, 0.085, 0.087, bind(shoulder, arm_bone, 0.62), u),
			Section.new(a + u * 0.055, 0.086, 0.086, bind(arm_bone), u),
			Section.new(a + u * 0.107, 0.076, 0.079, bind(arm_bone), u),
			Section.new(a + u * 0.137, 0.082, 0.081, bind(arm_bone), u),
			Section.new(a + u * 0.145, 0.081, 0.081, bind(arm_bone), u),
			Section.new(a + u * 0.161, 0.078, 0.078, bind(arm_bone), u),
			Section.new(a + u * 0.165, 0.066, 0.066, bind(arm_bone), u),
			Section.new(b - u * 0.063, 0.059, 0.061, bind(arm_bone), u),
			Section.new(b - u * 0.034, 0.062, 0.064, bind(arm_bone, fore, 0.13), u),
			Section.new(b, 0.059, 0.062, bind(arm_bone, fore, 0.50), u.lerp(v, 0.5)),
			Section.new(b + v * 0.036, 0.064, 0.064, bind(arm_bone, fore, 0.89), v),
			Section.new(b + v * 0.065, 0.059, 0.060, bind(fore), v),
			Section.new(b + v * 0.084, 0.062, 0.062, bind(fore), v),
			Section.new(b + v * 0.110, 0.050, 0.051, bind(fore), v)
		]
		cloth.cap(sleeve.front(), INK, true)
		cloth.panel(sleeve.slice(0, 6), PINE)
		cloth.panel(sleeve.slice(5, 7), GOLD)
		cloth.panel(sleeve.slice(6, 8), JADE)
		cloth.panel(sleeve.slice(7, 9), INK)
		cloth.panel(sleeve.slice(8), BLUE)
		cloth.cap(sleeve.back(), INK, false)

		var guard := [
			Section.new(b + v * 0.086, 0.063, 0.063, bind(fore), v),
			Section.new(b + v * 0.094, 0.069, 0.068, bind(fore), v),
			Section.new(b + v * 0.108, 0.068, 0.067, bind(fore), v),
			Section.new(b + v * 0.117, 0.063, 0.063, bind(fore), v),
			Section.new(c - v * 0.070, 0.051, 0.053, bind(fore), v),
			Section.new(c - v * 0.032, 0.045, 0.046, bind(fore), v),
			Section.new(c - v * 0.014, 0.042, 0.042, bind(fore, hand, 0.18), v),
			Section.new(c, 0.043, 0.041, bind(fore, hand, 0.5), v),
			Section.new(c + v * 0.021, 0.042, 0.043, bind(hand), v)
		]
		leather.cap(guard.front(), HIDE, true)
		hardware.panel(guard.slice(0, 3), BRASS)
		leather.panel(guard.slice(2, 6), HIDE, 6, 12)
		leather.panel(guard.slice(2, 6), INK, -6, 12)
		leather.panel(guard.slice(5), HIDE)
		leather.cap(guard.back(), HIDE, false)
		band(leather, c - v * 0.046, v, bind(fore), WELT, 0.053, 0.054, 0.023)
		band(hardware, c - v * 0.031, v, bind(fore), GOLD, 0.049, 0.050, 0.006)
		clasp(c - v * 0.105 + outward * 0.059, outward, bind(fore), 0.021, JADE)
		fist(hand, side, v, outward)

	func fist(hand: int, side: int, along: Vector3, out: Vector3) -> void:
		var grip := rest[hand] + Vector3(side * 0.072, -0.054, 0)
		var pair := bind(hand)
		leather.solid([
			Section.new(rest[hand] - along * 0.009, 0.035, 0.036, pair, along),
			Section.new(grip - along * 0.059, 0.039, 0.046, pair, along),
			Section.new(grip - along * 0.027, 0.043, 0.055, pair, along),
			Section.new(grip, 0.043, 0.055, pair, along),
			Section.new(grip + along * 0.019, 0.035, 0.051, pair, along),
			Section.new(grip + along * 0.025, 0.023, 0.043, pair, along)
		], INK)
		for i in 4:
			var p := grip + Vector3.BACK * (0.025 * i - 0.0375)
			var reach := 0.020 + 0.004 * sin(PI * i / 4.0)
			leather.solid([
				Section.new(p + out * 0.043, 0.011, 0.009, pair, -out, 12),
				Section.new(p + out * 0.032 + along * reach, 0.018, 0.013, pair, -out, 12),
				Section.new(p + out * 0.003 + along * (reach + 0.007), 0.015, 0.012, pair, -out, 12),
				Section.new(p - out * 0.027 + along * reach, 0.014, 0.012, pair, -out, 12),
				Section.new(p - out * 0.039 + along * 0.002, 0.012, 0.010, pair, -out, 12)
			], BLUE)
		var thumb := (along - out - Vector3.BACK * 0.65).normalized()
		leather.solid([
			Section.new(grip - along * 0.047 + Vector3.BACK * 0.031, 0.019, 0.020, pair, thumb, 12),
			Section.new(grip - along * 0.024 - out * 0.021 + Vector3.BACK * 0.044, 0.023, 0.025, pair, thumb, 12),
			Section.new(grip - out * 0.039 + Vector3.BACK * 0.029, 0.019, 0.021, pair, thumb, 12),
			Section.new(grip + along * 0.015 - out * 0.037 + Vector3.BACK * 0.012, 0.012, 0.014, pair, thumb, 12)
		], BLUE)

	func leg(side: int) -> void:
		var prefix := "Left" if side > 0 else "Right"
		var thigh := rig.find_bone(prefix + "UpperLeg")
		var shin := rig.find_bone(prefix + "LowerLeg")
		var foot := rig.find_bone(prefix + "Foot")
		var toes := rig.find_bone(prefix + "Toes")
		var a := rest[thigh]
		var b := rest[shin]
		var c := rest[foot]
		var outer := Vector3.RIGHT * side
		var thigh_pair := bind(thigh)
		var lower := bind(shin)
		var trousers := [
			Section.new(a + Vector3.UP * 0.052 - outer * 0.028, 0.077, 0.080, bind(hips, thigh, 0.13)),
			Section.new(a - outer * 0.017, 0.096, 0.104, bind(hips, thigh, 0.41)),
			Section.new(a + Vector3.DOWN * 0.072 - outer * 0.009, 0.101, 0.112, bind(hips, thigh, 0.85)),
			Section.new(a.lerp(b, 0.33), 0.096, 0.103, thigh_pair),
			Section.new(a.lerp(b, 0.52), 0.089, 0.094, thigh_pair),
			Section.new(a.lerp(b, 0.69), 0.076, 0.083, thigh_pair),
			Section.new(b + Vector3.UP * 0.090, 0.081, 0.083, thigh_pair),
			Section.new(b + Vector3.UP * 0.062, 0.070, 0.071, thigh_pair),
			Section.new(b + Vector3.UP * 0.032, 0.072, 0.075, bind(thigh, shin, 0.16)),
			Section.new(b, 0.069, 0.075, bind(thigh, shin, 0.50)),
			Section.new(b + Vector3.DOWN * 0.042, 0.071, 0.072, bind(thigh, shin, 0.87)),
			Section.new(b + Vector3.DOWN * 0.080, 0.065, 0.067, lower),
			Section.new(b + Vector3.DOWN * 0.106, 0.062, 0.064, lower)
		]
		cloth.cap(trousers.front(), INK, true)
		cloth.panel(trousers, BLUE, side * 6 - 2, 4)
		cloth.panel(trousers, INK, side * 6 + 2, 20)
		cloth.cap(trousers.back(), INK, false)
		if side < 0:
			band(leather, a.lerp(b, 0.45), Vector3.DOWN, thigh_pair, WELT, 0.097, 0.102, 0.032)
			clasp(a.lerp(b, 0.45) + outer * 0.098, outer, thigh_pair, 0.022, BRASS)

		var shaft := [
			Section.new(b + Vector3.DOWN * 0.052, 0.074, 0.076, lower),
			Section.new(b + Vector3.DOWN * 0.063, 0.081, 0.082, lower),
			Section.new(b + Vector3.DOWN * 0.074, 0.080, 0.082, lower),
			Section.new(b + Vector3.DOWN * 0.101, 0.077, 0.079, lower),
			Section.new(b + Vector3.DOWN * 0.114, 0.074, 0.075, lower),
			Section.new(b.lerp(c, 0.40) + Vector3.FORWARD * 0.009, 0.071, 0.078, lower),
			Section.new(b.lerp(c, 0.59) + Vector3.FORWARD * 0.008, 0.062, 0.069, lower),
			Section.new(c + Vector3.UP * 0.087, 0.048, 0.053, lower),
			Section.new(c + Vector3.UP * 0.060, 0.054, 0.058, lower),
			Section.new(c + Vector3.UP * 0.047, 0.050, 0.056, lower),
			Section.new(c + Vector3.UP * 0.028, 0.053, 0.061, bind(shin, foot, 0.16)),
			Section.new(c, 0.053, 0.067, bind(shin, foot, 0.60)),
			Section.new(c + Vector3.DOWN * 0.025, 0.053, 0.061, bind(foot))
		]
		leather.cap(shaft.front(), HIDE, true)
		leather.panel(shaft.slice(0, 2), WELT)
		hardware.panel(shaft.slice(1, 3), GOLD)
		leather.panel(shaft.slice(2, 5), PINE)
		leather.panel(shaft.slice(4), HIDE, 3, 18)
		leather.panel(shaft.slice(4), BLUE, -3, 6)
		leather.cap(shaft.back(), HIDE, false)
		band(leather, c + Vector3.UP * 0.061, Vector3.DOWN, lower, WELT, 0.057, 0.061, 0.026)
		clasp(c + Vector3.UP * 0.061 + outer * 0.057, outer, lower, 0.015, GOLD)
		boot(foot, toes)

	# Wider ball, narrow instep, a short heel and an upturned toe. All courses
	# use the same footprint and toe falloff so the welt stays sewn to the sole.
	func boot(foot: int, toes: int) -> void:
		var ankle := rest[foot]
		var toe := rest[toes]
		var ground := toe.y - 0.030
		var rows := []
		# Height, half-width, back and front offsets, toe lift.
		for cut in [
			[0.146, 0.046, -0.045, 0.051, 0.000],
			[0.122, 0.053, -0.053, 0.076, 0.000],
			[0.092, 0.057, -0.058, 0.118, 0.000],
			[0.078, 0.060, -0.060, 0.162, 0.002],
			[0.071, 0.063, -0.061, 0.187, 0.004],
			[0.052, 0.066, -0.064, 0.207, 0.010],
			[0.038, 0.067, -0.065, 0.212, 0.014],
			[0.034, 0.071, -0.068, 0.217, 0.015],
			[0.026, 0.071, -0.068, 0.217, 0.015],
			[0.009, 0.070, -0.067, 0.216, 0.018],
			[0.000, 0.065, -0.063, 0.211, 0.022]
		]:
			var back: float = ankle.z + cut[2]
			var tip: float = toe.z - 0.145 + cut[3]
			# Lower the welt and sole together, fading to zero at the ankle seam.
			var drop := 0.027 * (1.0 - smoothstep(0.038, 0.092, cut[0]))
			var at := Vector3(ankle.x, ground + cut[0] - drop, (back + tip) * 0.5)
			var row := Section.new(at, cut[1], (tip - back) * 0.5, bind(foot), Vector3.DOWN, 32)
			for i in 32:
				var p := row.points[i]
				var f := (p.z - back) / (tip - back)
				p.x = ankle.x + (p.x - ankle.x) * (0.92 + 0.19 * smoothstep(0.46, 0.78, f))
				p.y += cut[4] * smoothstep(0.72, 1.0, f)
				row.points[i] = p
				row.bindings.append(bind(foot, toes, smoothstep(toe.z - 0.038, toe.z + 0.043, p.z)))
			rows.append(row)
		leather.cap(rows.front(), HIDE, true)
		leather.panel(rows.slice(0, 5), HIDE)
		leather.panel(rows.slice(4, 7), INK, -6, 12)
		leather.panel(rows.slice(4, 7), HIDE, 6, 20)
		leather.panel(rows.slice(6, 9), WELT)
		leather.panel(rows.slice(8), SOLE)
		leather.cap(rows.back(), SOLE, false)
