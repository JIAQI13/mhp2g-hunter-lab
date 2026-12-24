extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const TRAILS := "res://scripts/dance_trails.gd"

var checks := 0
var failures: Array[String] = []
var pixels := {}
var ink: MeshInstance3D

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failures.append(label)
	return ok

func _run() -> void:
	if _check(ResourceLoader.exists(TRAILS), "missing " + TRAILS):
		var script := load(TRAILS) as Script
		if _check(script != null and script.can_instantiate(), "load trails"):
			var fx = script.new()
			if _check(fx is Node3D and fx.has_method("show_pose") and fx.has_method("reset"), "trails API"):
				root.add_child(fx)
				var meshes: Array[Node] = fx.find_children("*", "MeshInstance3D", true, false)
				if _check(meshes.size() == 1 and meshes[0].mesh != null, "one shared mesh"):
					ink = meshes[0]
					_exercise(fx)
					if failures.is_empty() and DisplayServer.get_name() != "headless":
						await _render(fx)
			fx.free()
	var written := Results.write("dance_trails_results.json", {
		"checks": checks, "failures": failures, "pixels": pixels,
	})
	quit(0 if written and failures.is_empty() else 1)

func _pose(t: int, move := "moon", stage := "windup") -> Dictionary:
	return {
		"tick": t, "move": move, "stage": stage,
		"left": Vector3(-1, 0, (t - 6) * 0.28), "left_pitch": 18.0,
		"right": Vector3(1, 0, 0), "right_pitch": 0.0,
	}

func _points() -> PackedVector3Array:
	if not ink.is_visible_in_tree() or not ink.mesh.get_surface_count():
		return PackedVector3Array()
	return ink.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]

func _exercise(fx) -> void:
	var mesh := ink.mesh
	var children: Array = fx.find_children("*", "", true, false)
	fx.position = Vector3(4, 2, 3)
	_check(_points().is_empty(), "cold start")
	_check(ink.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no trail shadow")
	fx.show_pose(_pose(0))
	_check(_points().is_empty(), "first sample only anchors")
	for t in range(1, 13):
		fx.show_pose(_pose(t))
	var points := _points()
	if not _check(not points.is_empty(), "moon glide visible"):
		return
	var bounds := mesh.get_aabb()
	_check(bounds.end.x < -0.5 and bounds.position.x > -2.2 and bounds.position.y > 0.03
		and bounds.end.y < 0.5 and bounds.size.z > 1.0, "local forefoot only, thin and above grid")
	var duplicate := _pose(12)
	duplicate.left = Vector3(8, 1, 8)
	for i in 40:
		fx.show_pose(duplicate)
	_check(_points() == points, "duplicate tick neither advances nor replaces history")
	fx.show_pose(_pose(13, "moon", "active"))
	_check(not _points().is_empty(), "active continues windup without a seam")
	for t in range(14, 40):
		var planted := _pose(13, "moon", "recovery")
		planted.tick = t
		planted.left_pitch = float(t % 25)
		planted.right.y = sin(t) * 0.2
		fx.show_pose(planted)
	_check(_points().is_empty(), "stationary, heel roll and vertical bob leave no marks")
	fx.reset()
	for t in 19:
		var rest := _pose(0)
		rest.tick = t
		fx.show_pose(rest)
	var start := _pose(1)
	start.tick = 19
	fx.show_pose(start)
	_check(not _points().is_empty(), "first glide segment after resting for a full trail lifetime")
	for t in range(20, 37):
		start.tick = t
		fx.show_pose(start)
	for t in [37, 38]:
		var restart := _pose(t - 35)
		restart.tick = t
		fx.show_pose(restart)
	_check(mesh.get_aabb().size.z > 0.55, "restarting at expiry keeps both new segments")
	fx.show_pose(_pose(40, "side"))
	fx.show_pose(_pose(41, "side"))
	_check(not _points().is_empty(), "side emits")
	fx.show_pose(_pose(42, "spin"))
	_check(_points().is_empty(), "switch does not bridge moves")
	fx.show_pose(_pose(43, "spin"))
	_check(not _points().is_empty(), "spin emits")
	fx.show_pose(_pose(45, "spin"))
	_check(_points().is_empty(), "skipped tick breaks trail")
	fx.show_pose(_pose(46, "spin"))
	_check(not _points().is_empty(), "resume after skip")
	fx.show_pose(_pose(44, "spin"))
	_check(_points().is_empty(), "rewind breaks trail")
	fx.show_pose(_pose(45, "spin"))
	fx.show_pose(_pose(45, "spin", "end"))
	_check(_points().is_empty(), "end clears even on the last sampled tick")
	for invalid in [_pose(3, "other"), {"tick": 3, "stage": "active"}, {}]:
		fx.show_pose(_pose(1))
		fx.show_pose(_pose(2))
		fx.show_pose(invalid)
		_check(_points().is_empty(), "unsupported or missing move clears")
		fx.show_pose(_pose(4))
		_check(_points().is_empty(), "no stale anchor after invalid pose")
	fx.reset()
	for t in 10:
		var both := _pose(t)
		both.right.z = -both.left.z
		fx.show_pose(both)
	var faces := mesh.get_faces()
	var joined := false
	for i in range(0, faces.size(), 3):
		if faces[i].x * faces[i + 1].x < 0.0 or faces[i].x * faces[i + 2].x < 0.0:
			joined = true
	_check(not joined and mesh.get_aabb().size.x > 2.0, "no triangle between moving feet")
	var jump := _pose(10)
	jump.right.x += 9.0
	fx.show_pose(jump)
	_check(not _points().is_empty() and mesh.get_aabb().end.x < 0.0, "discard only the teleported foot")
	fx.reset()
	for t in 300:
		var p := _pose(t, "side")
		p.left = Vector3(-1, 0, 0)
		p.right.z = 1.5 * sin(0.15 * t)
		p.tick += 1000000
		fx.show_pose(p)
	_check(not _points().is_empty() and mesh.get_aabb().position.x > 0.5, "right foot independent")
	_check(ink.mesh == mesh and mesh.get_surface_count() == 1 and _points().size() < 512
		and children == fx.find_children("*", "", true, false), "bounded geometry, stable nodes and mesh")
	fx.reset()
	fx.reset()
	_check(_points().is_empty(), "reset is immediate and idempotent")
	for t in 13:
		fx.show_pose(_pose(t))
	_check(_points() == points, "deterministic replay")
	fx.reset()
	fx.position = Vector3.ZERO

func _render(fx) -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 5.0
	camera.position = Vector3(-1, 6, 0)
	camera.rotation_degrees.x = -90
	await RenderingServer.frame_post_draw
	var blank := root.get_texture().get_image()
	for move in ["moon", "spin"]:
		fx.reset()
		for t in 13:
			var pose := _pose(t, move)
			if move == "spin":
				pose.left = Vector3(-1, 0, 0) + Vector3.BACK.rotated(Vector3.UP, t * 0.21) * 1.4
			fx.show_pose(pose)
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		_measure(image, move)
		if move == "moon":
			var cover := MeshInstance3D.new()
			cover.mesh = BoxMesh.new()
			cover.position = Vector3(ink.mesh.get_aabb().get_center().x, 0.8, 0.56)
			root.add_child(cover)
			await RenderingServer.frame_post_draw
			var covered := root.get_texture().get_image()
			fx.hide()
			await RenderingServer.frame_post_draw
			var off := root.get_texture().get_image()
			var center := Vector2i(camera.unproject_position(cover.position)
				* Vector2(image.get_size()) / root.get_visible_rect().size)
			var patch := Rect2i(center - Vector2i(50, 20), Vector2i(100, 40))
			_check(covered.get_region(patch).get_data() == off.get_region(patch).get_data()
				and covered.get_region(patch).get_data() != image.get_region(patch).get_data(),
				"GPU opaque foreground occludes trails")
			cover.free()
			fx.show()
			for t in range(13, 27):
				var still := _pose(12, "moon", "recovery")
				still.tick = t
				fx.show_pose(still)
			await RenderingServer.frame_post_draw
			_measure(root.get_texture().get_image(), "fade")
			_check(pixels.fade.lit > 0 and pixels.fade.lit < pixels.moon.lit * 0.4,
				"GPU visible but fading at 14 ticks")
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.fov = 50.0
	camera.position = Vector3(0, 3.5, -8)
	camera.look_at(Vector3.ZERO)
	for direction in [-1, 1]:
		fx.reset()
		for t in 13:
			var pose := _pose(t, "side")
			pose.left = Vector3((t - 6) * direction * 0.28, 0, 0)
			fx.show_pose(pose)
		await RenderingServer.frame_post_draw
		_measure(root.get_texture().get_image(), "side%d" % direction)
	var balance := float(pixels.side1.lit) / maxi(1, pixels["side-1"].lit)
	_check(balance > 0.7 and balance < 1.4, "GPU similar visibility in both glide directions")
	await _attack_layer(fx, camera)
	await _distant_spin(fx, camera)
	fx.reset()
	await RenderingServer.frame_post_draw
	_check(root.get_texture().get_image().get_data() == blank.get_data(), "GPU reset clears all pixels")
	camera.free()

func _attack_layer(fx, camera: Camera3D) -> void:
	# A short sweep on the same translucent red as the active damage fill.
	var warning := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(6, 6)
	warning.mesh = plane
	warning.position.y = 0.045
	var red := StandardMaterial3D.new()
	red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	red.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	red.albedo_color = Color(1, 0.09, 0.075, 0.67)
	warning.material_override = red
	root.add_child(warning)
	var foot := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(1.05, 0.44, 2.4)
	foot.mesh = box
	foot.position = Vector3(0.5, 0.22, -0.48)
	root.add_child(foot)
	camera.position = Vector3(0, 4.4, -9.8)
	camera.look_at(Vector3.ZERO)
	fx.reset()
	for t in 9:
		var p := _pose(t, "side", "active" if t >= 4 else "windup")
		var u := smoothstep(0.0, 16.0, t)
		p.right = Vector3(-0.5 + 2.0 * u, 0, -3.84 * u * (1.0 - u))
		p.left = Vector3(-2, 0, 0)
		fx.show_pose(p)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var cool := 0
	var danger := 0
	for y in image.get_height():
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			if c.b > 0.56 and c.b > c.r + 0.18:
				cool += 1
			if c.r > c.b + 0.3:
				danger += 1
	pixels.attack = {"cool": cool, "red": danger}
	_check(cool > image.get_width() * image.get_height() * 0.00015 and danger > cool * 25,
		"GPU short slide legible against attack fill without masking it")
	foot.free()
	warning.free()

func _distant_spin(fx, camera: Camera3D) -> void:
	# At the back of the turn the threads project almost edge-on.
	camera.position = Vector3(0, 4.4, -9.8)
	camera.look_at(Vector3.UP)
	fx.reset()
	for t in 14:
		var p := _pose(t, "spin", "active")
		p.left = Vector3.UP * 0.6 + Vector3.BACK.rotated(Vector3.UP, (t - 8) * 0.16) * 3.0
		fx.show_pose(p)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var readable := 0
	var band := int(image.get_width() * 0.10)
	for x in range(int(image.get_width() * 0.45), int(image.get_width() * 0.45) + band):
		var cool := 0
		for y in image.get_height():
			var c := image.get_pixel(x, y)
			if c.b > 0.58 and c.b > c.r + 0.18:
				cool += 1
		if cool >= 4:
			readable += 1
	pixels.distant_spin = {"readable": readable, "columns": band}
	_check(readable > band * 0.8, "GPU far arc has readable thickness at combat camera height")

func _measure(image: Image, move: String) -> void:
	var bg := image.get_pixel(0, 0)
	var lit := 0
	var warm := 0
	var peak := 0.0
	var paired := 0
	for y in image.get_height():
		var runs := 0
		var on := false
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			var bright := c.b > bg.b + 0.09
			if bright:
				lit += 1
				peak = maxf(peak, c.b)
				if not on:
					runs += 1
			if c.r > bg.r + 0.05 and c.r > c.b:
				warm += 1
			on = bright
		if runs == 2:
			paired += 1
	pixels[move] = {"lit": lit, "warm": warm, "peak": peak, "paired_rows": paired}
	var area := image.get_width() * image.get_height()
	if move == "fade":
		return
	var min_fraction := 0.00016 if move.begins_with("side") else 0.001
	_check(lit > area * min_fraction and lit < area * 0.018, move + " GPU fine, visible strokes not a zone")
	_check(warm == 0 and peak > 0.42 and peak < 0.97, move + " GPU cool without clipping")
	if move == "moon":
		_check(paired > image.get_height() * 0.15, "GPU two separated threads")
