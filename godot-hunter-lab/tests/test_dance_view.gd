extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const Events = preload("res://scripts/attack_events.gd")
const VIEW := "res://scripts/dance_view.gd"
const STANCE := {
	"left": Vector3(-1.25, 0, -0.45), "right": Vector3(1.25, 0, 0.45),
	"left_pitch": 0.0, "right_pitch": 0.0, "weight": 0.5, "dip": 0.0,
	"center": Vector3(-2.2, 0, 1.35), "radius": 2.3,
	"stage": "windup", "progress": 0.0, "beat": 1, "foot": "left",
}

var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures.append(label)
	return ok

func run() -> void:
	if check(ResourceLoader.exists(VIEW), "missing " + VIEW):
		var script := load(VIEW) as Script
		if check(script != null and script.can_instantiate(), "load view"):
			var view = script.new()
			if check(view is Node3D and view.has_method("show_pose") and view.has_method("hurt_volumes"), "view API"):
				root.add_child(view)
				view.position = Vector3(0, 0, 2.75)
				_exercise(view)
				if failures.is_empty():
					_check_turn(view)
					_check_shapes(view)
					if DisplayServer.get_name() != "headless":
						await _render(view)
			view.free()
	var written := Results.write("dance_view_results.json", {
		"checks": checks, "failures": failures, "engine": Engine.get_version_info().string,
	})
	quit(0 if written and failures.is_empty() else 1)

func _touches(volumes: Array, point: Vector3) -> bool:
	var probe := {"kind": "sphere", "a": point, "radius": 0.02}
	for volume in volumes:
		if Events.volumes_intersect(probe, volume):
			return true
	return false

func _bottom(rig: Skeleton3D) -> float:
	var leg := rig.get_node("Leg") as MeshInstance3D
	var arrays := leg.mesh.surface_get_arrays(0)
	var palette: Array[Transform3D] = []
	for i in leg.skin.get_bind_count():
		palette.append(rig.global_transform * rig.get_bone_pose(i) * leg.skin.get_bind_pose(i))
	var low := INF
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		var y := 0.0
		for k in range(i * 4, i * 4 + 4):
			y += (palette[arrays[Mesh.ARRAY_BONES][k]] * vertices[i]).y * arrays[Mesh.ARRAY_WEIGHTS][k]
		low = minf(low, y)
	return low

func _toe_count(mesh: Mesh) -> int:
	# Project complete tip triangles, not just their sparse vertices, onto X.
	var faces := mesh.get_faces()
	var spans: Array[Vector2] = []
	for i in range(0, faces.size(), 3):
		var a := faces[i]
		var b := faces[i + 1]
		var c := faces[i + 2]
		if maxf(a.z, maxf(b.z, c.z)) < -0.4:
			spans.append(Vector2(minf(a.x, minf(b.x, c.x)), maxf(a.x, maxf(b.x, c.x))))
	spans.sort()
	var edge := -INF
	var count := 0
	for span in spans:
		if span.x > edge + 0.001:
			count += 1
		edge = maxf(edge, span.y)
	return count

func _bare_legs(dancer: Node3D) -> bool:
	check(not dancer.get_node("Pelvis") is MeshInstance3D, "no torso or clothing at hip")
	check(dancer.find_children("*", "MeshInstance3D", true, false).size() == 6,
		"only two bare legs and two merged pearl/chain pairs")
	for side in ["Left", "Right"]:
		var rig := dancer.get_node_or_null(side) as Skeleton3D
		if not check(rig and rig.has_node("Leg") and rig.has_node("Shin/Pearls") and rig.has_node("Shin/Chain"),
				side + " barefoot rig with pearl anklet"):
			return false
		var leg := rig.get_node("Leg") as MeshInstance3D
		var arrays := leg.mesh.surface_get_arrays(0)
		var tip := Vector3.ZERO
		var arch := INF
		var capped := false
		var medial := 1.0 if side == "Left" else -1.0
		for p in arrays[Mesh.ARRAY_VERTEX]:
			if p.z < tip.z:
				tip = p
			if p.z > 0.55 and p.z < 0.95 and p.x * medial > 0.12:
				arch = minf(arch, p.y)
			if p.y > 9.1 and absf(p.x) < 0.01 and absf(p.z - 1.37) < 0.05:
				capped = true
		check(_toe_count(leg.mesh) == 5 and tip.x * medial > 0.2, side + " five toes, big toe medial")
		check(arch > 0.08 and arch < 0.40 and capped and leg.get_aabb().end.y < 9.2,
			side + " raised arch and capped thigh")
		var beads := rig.get_node("Shin/Pearls") as MeshInstance3D
		var wire := rig.get_node("Shin/Chain") as MeshInstance3D
		var points: PackedVector3Array = beads.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		check(points.size() % 17 == 0 and points[-1].x * medial < 0 and wire.mesh.get_surface_count() == 1,
			side + " sixteen pearls and outer drop")
		check(leg.mesh.get_surface_count() == 1 and leg.material_override.roughness > 0.45,
			side + " single matte skin surface")
	return true

func _heel(rig: Skeleton3D) -> Vector3:
	return rig.global_transform * rig.get_bone_pose(rig.find_bone("foot")) * Vector3(0, 0.1, 1.6)

func _exercise(view) -> void:
	check(view.hurt_volumes().is_empty(), "no targets before first pose")
	var pose := STANCE.duplicate()
	view.show_pose(pose, false, false)
	var mark := view.get_node_or_null("Landing") as MeshInstance3D
	if not check(mark and mark.is_visible_in_tree() and mark.material_override is ShaderMaterial,
			"windup visible even without fallback"):
		return
	_check_circle(view, mark, pose)
	var ink := mark.material_override as ShaderMaterial
	check(not ink.get_shader_parameter("strike") and ink.get_shader_parameter("opacity") > 0.0,
		"early warning, not active")
	view.show_pose(pose, true, false)
	var dancer := view.get_node_or_null("Dancer") as Node3D
	if not check(dancer and dancer.is_visible_in_tree(), "procedural dancer"):
		return
	if not _bare_legs(dancer):
		return
	var pelvis := dancer.get_node("Pelvis") as Node3D
	var neutral := pelvis.position
	check(absf(neutral.y - 9.0) < 0.25, "standing hip height")
	var rest: Array[Dictionary] = view.hurt_volumes()
	check(not rest.is_empty() and not _touches(rest, Vector3(0, 0.4, 2.75)), "space between feet")
	for v in rest:
		check(not Events.read_volume(v).is_empty() and v.kind == "capsule" and v.a != v.b
			and v.radius > 0 and v.radius < 0.8, "combat capsule in metres")
	for side in ["left", "right"]:
		var ball: Vector3 = view.to_global(pose[side])
		for offset in [Vector3(0, 0.18, -0.58), Vector3.ZERO, Vector3(0, 0.3, 0.8), Vector3(0, 0.18, 1.6)]:
			check(_touches(rest, ball + offset), "foot coverage " + side + str(offset))
		_check_leg(dancer, side.capitalize(), rest)

	var left := dancer.get_node("Left") as Skeleton3D
	var leg := left.get_node("Leg") as MeshInstance3D
	var skin := leg.material_override as StandardMaterial3D
	var flat_heel := _heel(left)
	var pearls := left.get_node("Shin/Pearls") as MeshInstance3D
	var loop := pearls.mesh
	var ankle_height := pearls.global_position.y
	check(absf(_bottom(left)) < 0.01, "flat soles")
	pose.left_pitch = 25.0
	pose.weight = 0.0
	pose.dip = 0.42
	pose.progress = 0.75
	view.show_pose(pose, true, true)
	var raised := _heel(left)
	check(raised.y - flat_heel.y > 0.6 and absf(_bottom(left)) < 0.001,
		"heel turns up around planted toe, no floor penetration")
	check(pearls.global_position.y > ankle_height + 0.4 and pearls.mesh == loop, "static anklet follows ankle")
	check(_touches(view.hurt_volumes(), raised) and not _touches(view.hurt_volumes(), flat_heel)
		and _touches(rest, flat_heel), "heel follows foot without rewriting previous hit snapshot")
	check(pelvis.position.x > neutral.x and is_equal_approx(neutral.y - pelvis.position.y, 0.42),
		"dip and load the right leg")
	check(skin.emission_enabled and is_equal_approx(ink.get_shader_parameter("phase"), 0.75),
		"hit flash and windup clock")

	pose.left = Vector3(-2.2, 1.1, -1.35)
	pose.right = Vector3(2.2, 0, 1.35)
	pose.center = Vector3(2.1, 0, -1.3)
	pose.radius = 1.65
	pose.stage = "active"
	pose.progress = 0.1
	pose.beat = 3
	pose.foot = "right"
	view.show_pose(pose, true, false)
	_check_circle(view, mark, pose)
	check(ink.get_shader_parameter("strike") and not skin.emission_enabled, "strike distinct from hit flash")
	check(is_equal_approx(_bottom(left), 1.1) and _touches(view.hurt_volumes(), view.to_global(pose.left))
		and not _touches(view.hurt_volumes(), flat_heel), "airborne pose with no stale foot")
	for side in ["Left", "Right"]:
		_check_leg(dancer, side, view.hurt_volumes())
	_check_world(view)
	view.show_pose(pose, false, false)
	check(not dancer.is_visible_in_tree() and view.hurt_volumes().is_empty()
		and mark.is_visible_in_tree() and ink.get_shader_parameter("strike"), "model mode has only warning")
	pose.stage = "recovery"
	pose.progress = 0.7
	view.show_pose(pose, false, false)
	check(not ink.get_shader_parameter("strike") and ink.get_shader_parameter("opacity") < 0.5,
		"recovery fades")
	pose.stage = "end"
	view.show_pose(pose, true, false)
	check(not mark.visible and dancer.visible and dancer.get_node("Left/Leg") == leg
		and leg.material_override == skin, "no end warning, reuse fallback")
	pose.left.y = 0.0
	pose.left_pitch = 0.0
	pose.right_pitch = 25.0
	pose.weight = 1.0
	pose.dip = 0.0
	pose.stage = "windup"
	pose.progress = 0.0
	view.show_pose(pose, true, false)
	var right := dancer.get_node("Right") as Skeleton3D
	var right_heel := _heel(right)
	check(right_heel.y > 0.7 and _touches(view.hurt_volumes(), right_heel)
		and absf(_bottom(right)) < 0.01, "right heel up on planted toe")
	check(pelvis.position.x < neutral.x and pelvis.position.y > 8.0 and mark.visible,
		"left support at full stride and new warning after end")
	_check_leg(dancer, "Left", view.hurt_volumes())
	_check_leg(dancer, "Right", view.hurt_volumes())

func _check_circle(view: Node3D, mark: MeshInstance3D, pose: Dictionary) -> void:
	var delta := mark.global_position - view.to_global(pose.center)
	var size := mark.get_aabb().size * mark.scale
	check(mark.visible and delta.slide(Vector3.UP).length() < 0.001 and delta.y > 0.03 and delta.y < 0.08,
		"landing center immediately above grid")
	check(is_equal_approx(size.x, 2.0 * pose.radius) and is_equal_approx(size.z, size.x),
		"fixed damage diameter, not a growing boundary")

func _check_leg(dancer: Node3D, side: String, volumes: Array) -> void:
	var rig := dancer.get_node(side) as Skeleton3D
	var shin := rig.get_node("Shin") as Node3D
	var thigh := rig.global_transform * rig.get_bone_pose(rig.find_bone("thigh"))
	var pelvis := dancer.get_node("Pelvis") as Node3D
	var ankle := shin.global_position
	var knee := thigh.origin
	var hip := thigh * (Vector3.UP * 4.40)
	var joint := pelvis.global_position + Vector3.RIGHT * (-0.82 if side == "Left" else 0.82)
	check(hip.distance_to(joint) < 0.001 and knee.z < ankle.lerp(hip, 0.5).z,
		side + " fixed length to hip with forward bend")
	check(ankle.distance_to(knee) > 3.8 and ankle.distance_to(knee) < 4.4
		and shin.global_basis.y.normalized().dot(ankle.direction_to(knee)) > 0.999, side + " articulated shin")
	for i in range(6):
		check(_touches(volumes, ankle.lerp(knee, i * 0.2)), side + " calf coverage %d" % i)
	check(not _touches(volumes, thigh * (Vector3.UP * 2)), side + " no thigh target")

func _check_world(view) -> void:
	var before: Array[Dictionary] = view.hurt_volumes()
	var frame: Transform3D = view.transform
	var change := Transform3D(Basis(Vector3.UP, 0.63).scaled(Vector3.ONE * 0.7), Vector3(4, 2, -1))
	view.transform = change * frame
	var after: Array[Dictionary] = view.hurt_volumes()
	check(after.size() == before.size(), "same targets under transform")
	for i in mini(before.size(), after.size()):
		check(after[i].a.is_equal_approx(change * before[i].a) and after[i].b.is_equal_approx(change * before[i].b)
			and is_equal_approx(after[i].radius, 0.7 * before[i].radius), "world capsule %d" % i)
	view.transform = frame

func _check_turn(view) -> void:
	var pose := STANCE.duplicate()
	pose.left_pitch = 24.0
	pose.right_pitch = 9.0
	pose.weight = 0.8
	pose.dip = 0.2
	view.show_pose(pose, true, false)
	var before: Array[Dictionary] = view.hurt_volumes()
	pose.yaw = 1.37
	var body := Basis(Vector3.UP, pose.yaw)
	pose.left = body * pose.left
	pose.right = body * pose.right
	view.show_pose(pose, true, false)
	var after: Array[Dictionary] = view.hurt_volumes()
	check(after.size() == before.size(), "turn preserves capsule count")
	for i in mini(before.size(), after.size()):
		check(after[i].a.distance_to(view.to_global(body * view.to_local(before[i].a))) < 0.001
			and after[i].b.distance_to(view.to_global(body * view.to_local(before[i].b))) < 0.001,
			"body turn rotates entire IK and capsule %d once" % i)
	pose.left_yaw = 0.48
	pose.right_yaw = -0.59
	view.show_pose(pose, true, false)
	var pelvis := view.get_node("Dancer/Pelvis") as Node3D
	for side in ["left", "right"]:
		var rig := view.get_node("Dancer/" + side.capitalize()) as Skeleton3D
		var toes := rig.global_transform * rig.get_bone_pose(rig.find_bone("toes"))
		var foot := rig.global_transform * rig.get_bone_pose(rig.find_bone("foot"))
		var thigh := rig.global_transform * rig.get_bone_pose(rig.find_bone("thigh"))
		var flat := Transform3D(Basis(Vector3.UP, pose.yaw + pose[side + "_yaw"]), pose[side])
		var raised := flat.rotated_local(Vector3.RIGHT, -deg_to_rad(pose[side + "_pitch"]))
		check(toes.is_equal_approx(view.global_transform * flat)
			and foot.is_equal_approx(view.global_transform * raised), side + " stage ball, local yaw then pitch")
		var sign_x := -1.0 if side == "left" else 1.0
		var hip := pelvis.global_position + body.x * (sign_x * 0.82)
		check(hip.distance_to(thigh * (Vector3.UP * 4.4)) < 0.001, side + " hips follow body, not foot yaw")
		var ankle: Vector3 = view.to_global(raised * Vector3(0, 0.7, 1.37))
		check(ankle.distance_to(rig.get_node("Shin").global_position) < 0.001
			and _touches(view.hurt_volumes(), ankle), side + " anklet and shin turn together")
		var tip: Vector3 = view.to_global(flat * Vector3(-0.31 * sign_x, 0.16, -0.68))
		check(_touches(view.hurt_volumes(), tip) and _touches(view.hurt_volumes(), _heel(rig)),
			side + " turned toe and heel targets")
	_check_world(view)

func _check_shapes(view) -> void:
	var pose := STANCE.duplicate()
	pose.shape = "lane"
	pose.lane_end = Vector3(3.1, 0, -1.75)
	pose.radius = 0.82
	pose.yaw = -1.3
	var mark := view.get_node("Landing") as MeshInstance3D
	for fallback in [true, false]:
		view.show_pose(pose, fallback, false)
		var mid: Vector3 = (pose.center + pose.lane_end) * 0.5
		var axis: Vector3 = pose.center.direction_to(pose.lane_end)
		check(mark.visible and mark.position.slide(Vector3.UP).distance_to(mid) < 0.001,
			"lane midpoint follows stage endpoints")
		var length: float = pose.center.distance_to(pose.lane_end) + 2.0 * pose.radius
		check(is_equal_approx((mark.basis.inverse() * (axis * length)).length(), 2.0)
			and is_equal_approx((mark.basis.inverse() * (axis.cross(Vector3.UP) * pose.radius)).length(), 1.0),
			"lane plane spans both caps and diameter")
		pose.lane_end = Vector3(-3, 0, -2)
	pose.lane_end = pose.center
	view.show_pose(pose, false, false)
	_check_circle(view, mark, pose)
	pose.shape = "ring"
	pose.inner = 0.35
	pose.center = Vector3(0.8, 0, -0.3)
	view.show_pose(pose, true, false)
	_check_circle(view, mark, pose)
	view.show_pose(STANCE, true, false)
	_check_circle(view, mark, STANCE)
	check(_heel(view.get_node("Dancer/Left")).distance_to(
		view.to_global(STANCE.left + Vector3(0, 0.1, 1.6))) < 0.001, "missing yaw resets previous turn")

func _pixel(image: Image, camera: Camera3D, point: Vector3) -> Color:
	var ratio := Vector2(image.get_size()) / root.get_visible_rect().size
	return image.get_pixelv(Vector2i(camera.unproject_position(point) * ratio))

func _check_boundaries(view, camera: Camera3D) -> void:
	camera.position = view.to_global(Vector3.UP * 6)
	var pose := STANCE.duplicate()
	pose.yaw = -0.87
	for shape in ["lane", "ring"]:
		pose.shape = shape
		var inside: Array[Vector3] = []
		var outside: Array[Vector3] = []
		var fill: Vector3
		# Probe both sides of each mathematical boundary, independently of
		# the plane transform and shader UVs.
		if shape == "lane":
			pose.radius = 0.8
			pose.center = Vector3(-2.6, 0, 1.55)
			pose.lane_end = Vector3(2.6, 0, -1.55)
			var axis: Vector3 = pose.center.direction_to(pose.lane_end)
			var normal := axis.cross(Vector3.UP)
			for t in [0.0, 0.22, 0.5, 0.78, 1.0]:
				var point: Vector3 = pose.center.lerp(pose.lane_end, t)
				for side in [normal, -normal]:
					inside.append(point + side * 0.77)
					outside.append(point + side * 0.83)
			for sign_x in [-1.0, 1.0]:
				var end: Vector3 = pose.center if sign_x < 0 else pose.lane_end
				for dir in [axis, (axis + normal).normalized(), (axis - normal).normalized()]:
					inside.append(end + dir * sign_x * 0.77)
					outside.append(end + dir * sign_x * 0.83)
			fill = normal * 0.35
		else:
			pose.center = Vector3(0.35, 0, -0.2)
			pose.inner = 1.35
			pose.radius = 2.45
			outside.append(pose.center)
			for i in 12:
				var dir := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 12)
				inside.append(pose.center + dir * 1.38)
				inside.append(pose.center + dir * 2.42)
				outside.append(pose.center + dir * 1.32)
				outside.append(pose.center + dir * 2.48)
			fill = pose.center + Vector3.RIGHT * 1.65
		for stage in ["windup", "active", "recovery"]:
			pose.stage = stage
			pose.progress = 1.0 if stage == "recovery" else 0.57
			view.show_pose(pose, false, false)
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			var background := image.get_pixel(0, 0)
			var label: String = shape + "_" + stage
			if stage == "recovery":
				check(_pixel(image, camera, view.to_global(fill)).is_equal_approx(background), label + " clear")
				continue
			for p in inside:
				check(_pixel(image, camera, view.to_global(p)).r > background.r + 0.10, label + " in " + str(p))
			for p in outside:
				check(_pixel(image, camera, view.to_global(p)).is_equal_approx(background), label + " out " + str(p))
			var color := _pixel(image, camera, view.to_global(fill))
			if stage == "windup":
				check(color.r > color.g and color.g > color.b + 0.03, label + " gold fill")
			else:
				check(color.r > 0.45 and color.r > color.g * 2.0, label + " red fill")
			if "--capture" in OS.get_cmdline_user_args():
				check(image.save_png(Results.directory().path_join(label + ".png")) == OK, "capture " + label)

func _check_skin(view, camera: Camera3D) -> void:
	# Orthographic front view: the projected shin and forefoot must move
	# with the IK. A mesh stuck in bind pose paints the gap instead.
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("102030")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color.WHITE
	env.ambient_light_energy = 0.15
	camera.environment = env
	camera.position = Vector3(0, 2.3, -8)
	camera.rotation_degrees = Vector3(0, 180, 0)
	var light := DirectionalLight3D.new()
	light.rotation_degrees.y = 180
	light.light_energy = 0.55
	root.add_child(light)
	var pose := STANCE.duplicate()
	pose.stage = "end"
	var lit := {}
	for step in 2:
		if step == 1:
			pose.left = Vector3(-2.2, 1.1, -1.35)
			pose.right = Vector3(2.2, 0, 1.35)
			pose.left_pitch = 25.0
		view.show_pose(pose, true, false)
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var background := image.get_pixel(0, 0)
		check(_pixel(image, camera, view.to_global(Vector3.UP * 2)).is_equal_approx(background),
			"GPU no leg in bind pose %d" % step)
		for side in ["left", "right"]:
			var shin := view.get_node("Dancer/" + side.capitalize() + "/Shin") as Node3D
			var calf := shin.to_global(Vector3.UP * 1.55)
			var ball: Vector3 = view.to_global(pose[side] + Vector3.UP * 0.17)
			var skin := _pixel(image, camera, calf)
			var foot := _pixel(image, camera, ball)
			var label := "GPU %s step %d " % [side, step]
			check(foot.r > 0.25 and foot.r > foot.b, label + "foot follows ball")
			check(skin.r > 0.4 and skin.r > skin.g + 0.045 and skin.g > skin.b + 0.015,
				label + "warm skin follows shin: " + str(skin))
			if step == 1:
				lit[calf] = skin
				var old_ball: Vector3 = view.to_global(STANCE[side] + Vector3.UP * 0.17)
				check(_pixel(image, camera, old_ball).is_equal_approx(background), label + "old foot cleared")
	light.rotation_degrees.y = 0
	await RenderingServer.frame_post_draw
	var backlit := root.get_texture().get_image()
	for calf in lit:
		check(lit[calf].r > _pixel(backlit, camera, calf).r + 0.12, "GPU calf normals face out")
	light.free()

func _render(view) -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 6.0
	var pose := STANCE.duplicate()
	var center: Vector3 = view.to_global(pose.center)
	camera.position = center + Vector3.UP * 6
	camera.rotation_degrees.x = -90
	var samples := {}
	for stage in ["end", "windup", "active", "recovery"]:
		pose.stage = stage
		pose.progress = 1.0 if stage == "recovery" else 0.6
		view.show_pose(pose, false, false)
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var ratio := Vector2(image.get_size()) / root.get_visible_rect().size
		# The diagonal probe is outside the disk but still inside the plane.
		for probe in [Vector3(0.85, 0, 0), Vector3(2, 0, 2)]:
			var pixel := Vector2i(camera.unproject_position(center + probe) * ratio)
			var color := image.get_pixelv(pixel)
			if stage == "end":
				samples[probe] = color
			elif stage == "recovery" or probe.z > 0:
				check(color.is_equal_approx(samples[probe]), stage + " clear outside or cooled")
			elif stage == "windup":
				check(color.r > samples[probe].r + 0.10, "windup fill visible")
				samples.windup = color
			else:
				check(color.r > samples.windup.r + 0.15 and color.r > 2.0 * color.g, "active red fill")
	await _check_boundaries(view, camera)
	await _check_skin(view, camera)
	await _stage_lighting(view, camera)
	camera.free()

func _stage_lighting(view, camera: Camera3D) -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("152335")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c8dfff")
	env.ambient_light_energy = 0.7
	camera.environment = env
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55, -35, 0)
	light.light_energy = 1.5
	light.shadow_enabled = true
	root.add_child(light)
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.fov = 50.0
	camera.position = Vector3(-1, 2.7, -2)
	camera.look_at(Vector3(0, 1.15, 3.0))
	var pose := STANCE.duplicate()
	pose.stage = "end"
	view.show_pose(pose, true, false)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	for side in ["left", "right"]:
		var instep := _pixel(image, camera, view.to_global(pose[side] + Vector3(0, 0.45, 0.28)))
		var shin := view.get_node("Dancer/" + side.capitalize() + "/Shin") as Node3D
		var calf := _pixel(image, camera, shin.to_global(Vector3.UP * 1.55))
		check(instep.r > instep.b + 0.08 and instep.g < 0.96 and instep.r > 0.45,
			"GPU %s no blown-out instep: %s" % [side, instep])
		check(calf.r > calf.b + 0.035 and calf.r > 0.35, "GPU %s warm calf: %s" % [side, calf])
	var ground := MeshInstance3D.new()
	if "--capture" in OS.get_cmdline_user_args():
		var plane := PlaneMesh.new()
		plane.size = Vector2(70, 70)
		ground.mesh = plane
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color("263c48")
		ground.material_override = mat
		root.add_child(ground)
		pose.center = pose.left
		pose.progress = 0.65
		for stage in ["windup", "active", "end"]:
			pose.stage = stage
			var wide: bool = stage == "windup"
			pose.left.y = 1.1 if wide else 0.0
			pose.left_pitch = 0.0 if stage == "active" else 25.0
			pose.right_pitch = 18.0 if stage == "active" else 0.0
			pose.weight = 0.88 if stage == "active" else 0.12
			pose.dip = 0.42 if stage == "active" else 0.0
			camera.position = Vector3(-3, 6, -9) if wide else Vector3(-1, 2.7, -2)
			camera.look_at(Vector3(0, 4.35 if wide else 1.15, 3.0))
			if stage == "end":
				camera.position = Vector3(1.2, 1.65, 0.45)
				camera.look_at(Vector3(-1.25, 0.87, 2.7))
			view.show_pose(pose, true, false)
			await RenderingServer.frame_post_draw
			var path := Results.directory().path_join(stage + ".png")
			check(root.get_texture().get_image().save_png(path) == OK, "capture " + stage)
	await _turned_heels(view, camera)
	ground.free()
	light.free()

func _turned_heels(view, camera: Camera3D) -> void:
	var pose := STANCE.duplicate()
	pose.yaw = 0.83
	pose.left_yaw = -0.38
	pose.right_yaw = 0.3
	pose.left_pitch = 23.0
	pose.left = pose.left.rotated(Vector3.UP, pose.yaw)
	pose.right = pose.right.rotated(Vector3.UP, pose.yaw)
	pose.shape = "ring"
	pose.center = pose.right
	pose.inner = 1.7
	pose.radius = 3.4
	pose.progress = 0.68
	camera.position = Vector3(0.6, 3.7, -4.4)
	camera.look_at(view.to_global(Vector3(0.3, 1.1, 0)))
	view.show_pose(pose, true, false)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	for side in ["left", "right"]:
		var offset := Vector3(0, 0.29, 1.5).rotated(Vector3.RIGHT, -deg_to_rad(pose[side + "_pitch"]))
		var heel: Vector3 = view.to_global(pose[side] + offset.rotated(Vector3.UP, pose.yaw + pose[side + "_yaw"]))
		var color := _pixel(image, camera, heel)
		check(color.r > 0.5 and color.g > 0.4 and color.r > color.b and _touches(view.hurt_volumes(), heel),
			"GPU turned " + side + " heel matches capsule")
	if "--capture" in OS.get_cmdline_user_args():
		check(image.save_png(Results.directory().path_join("turn.png")) == OK, "capture turn")
