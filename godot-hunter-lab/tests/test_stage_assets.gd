extends SceneTree

const View = preload("res://scripts/stage_view.gd")
const Output = preload("res://tests/result_output.gd")
var failures: Array[String] = []
var checks: int = 0
var screenshots: Array[String] = []

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		push_error("ASSERT FAIL: " + label)

func _initialize() -> void:
	call_deferred("run")

func vector(value: Array) -> Vector3:
	return Vector3(value[0], value[1], value[2])

func capture(camera: Camera3D, position: Vector3, target: Vector3, name: String) -> void:
	camera.position = position
	camera.look_at(target)
	await process_frame
	await RenderingServer.frame_post_draw
	var path: String = Output.path("user://stage008_" + name + ".png")
	check(root.get_texture().get_image().save_png(path) == OK, "GPU screenshot " + name)
	screenshots.append(path)

func run() -> void:
	var started: int = Time.get_ticks_msec()
	var data: Dictionary = View.load_data()
	check(not data.is_empty(), "load verified stage schema")
	if data.is_empty():
		quit(1)
		return
	check(data.provenance.sources[0].sha256 == "ca74dcce1de4e1a22bbe431fce61dbbfe4d94742f7ad8d441d3e636a8672193d", "original PAC identity")
	check(data.provenance.sources[1].sha256 == "b10050d088725ca9d6af692ca09145b5c437984428a9b186e563c22ba7e7db25", "original overlay identity")
	check(data.provenance.stage_sha1 == "79cb365dc5282b41295dcf3d19c521cd594dae9c", "EBOOT original SHA1 table")
	check(data.provenance.static_commands_raw_hex == "01008003000000000100800400000000", "static draw commands")
	check(data.name_verified == null, "no invented place name")
	for golden in data.goldens:
		var surface: Dictionary = data.surfaces[int(golden.group_id) - 6]
		var index: int = int(golden.index)
		var expected: Vector3 = (vector(golden.position_source) - vector(data.source_center)) * 0.01
		check(vector(surface.vertices[index]).distance_to(expected) < 0.00001, "PMO scale applied once / source recenter")
		check(surface.colors_rgba8[index] == golden.color_source, "original vertex color")
		for k in range(2):
			check(absf(surface.uvs[index][k] - golden.uv_source[k] * surface.uv_scale_source[k]) < 0.000001, "mesh-owned UV scale")
	check(absf(data.surfaces[0].uv_scale_source[1] - 1.166406273841858) < 0.0000001, "mesh3 V scale")
	check(data.surfaces[2].uv_scale_source == [1.0, 1.0], "mesh4 UV scale")
	var near_max_y: float = 0
	for point in data.surfaces[1].vertices:
		if absf(point[0]) <= 10 and absf(point[2]) <= 10:
			near_max_y = maxf(near_max_y, point[1])
	check(absf(near_max_y - 0.34786670088768007) < 0.0001, "group7 nearby relief not flattened")
	for texture in data.textures:
		check(FileAccess.get_sha256(texture.path) == texture.png_sha256, "PNG digest")
		var image := Image.load_from_file(ProjectSettings.globalize_path(texture.path))
		check(image.get_width() == texture.width and image.get_height() == texture.height, "CLUT texture dimensions")
		image.convert(Image.FORMAT_RGBA8)
		var hashing := HashingContext.new()
		hashing.start(HashingContext.HASH_SHA256)
		hashing.update(image.get_data())
		check(hashing.finish().hex_encode() == texture.rgba_sha256, "palette0 decoded RGBA digest")
	check(data.floor.source_triangle_ids.size() == 50 and data.floor.visual_source_triangle_ids.size() == 309, "bounded source triangles")
	check(data.floor.triangles.size() == 68 and data.floor.hits_area_source == 4000000 and absf(data.floor.visual_area_source - 4000000) < 0.1, "correct clipping area, no seam duplication")
	check(data.floor.grid_samples.size() == 121, "original HITS grid coverage")
	var malformed: Dictionary = data.duplicate(true)
	malformed.surfaces[0].indices[0] = -1
	check(not View.valid_data(malformed), "reject invalid index")
	malformed = data.duplicate(true)
	malformed.surfaces[0].colors_rgba8[0] = []
	check(not View.valid_data(malformed), "reject absent source color")
	malformed = data.duplicate(true)
	malformed.floor.triangles[0][0][1] = 1
	check(not View.valid_data(malformed), "reject hidden nonflat floor")
	var world := Node3D.new()
	root.add_child(world)
	var stage := View.new()
	world.add_child(stage)
	check(stage.configure(data), "configure independent StageView")
	check(stage.configure(data) and stage.get_child_count() == 2, "idempotent resource replacement")
	check(not stage.configure(malformed) and stage.data == data, "failed configuration retains valid resources")
	check(stage.visual_mesh.mesh.get_surface_count() == 3, "all static groups present")
	for s in range(3):
		var arrays: Array = stage.visual_mesh.mesh.surface_get_arrays(s)
		check(arrays[Mesh.ARRAY_VERTEX].size() == data.surfaces[s].vertices.size(), "GPU mesh vertex count")
		check(arrays[Mesh.ARRAY_COLOR].size() == data.surfaces[s].colors_rgba8.size(), "GPU source colors")
		var source_unchanged := true
		for i in range(data.surfaces[s].vertices.size()):
			source_unchanged = source_unchanged and arrays[Mesh.ARRAY_VERTEX][i].distance_to(vector(data.surfaces[s].vertices[i])) < 0.0001 and arrays[Mesh.ARRAY_TEX_UV][i].distance_to(Vector2(data.surfaces[s].uvs[i][0], data.surfaces[s].uvs[i][1])) < 0.0001
		check(source_unchanged, "single-player default preserves every source vertex andUV")
		var material: StandardMaterial3D = stage.visual_mesh.mesh.surface_get_material(s)
		check(material.vertex_color_use_as_albedo and material.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED, "baked vertex shading retained")
	check(stage.floor_body.collision_layer == 1 and stage.floor_body.get_child_count() == 1, "only floor static collision")
	var moved := Transform3D(Basis.IDENTITY, Vector3(2, 0, 3))
	stage.set_stage_transform(moved)
	check(stage.visual_mesh.transform == moved and stage.floor_body.transform == moved, "shared static transform")
	stage.set_stage_transform(Transform3D.IDENTITY)
	await physics_frame
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	for sample in data.floor.grid_samples:
		var x: float = (sample.source_xz[0] - 12500) * 0.01
		var z: float = (sample.source_xz[1] - 12500) * 0.01
		# Corner/edge rays slightly inset to avoid finite-precision shape boundary ambiguity.
		x = clampf(x, -9.999, 9.999)
		z = clampf(z, -9.999, 9.999)
		var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 2, z), Vector3(x, -2, z), 1))
		check(not hit.is_empty() and absf(hit.position.y) < 0.00001, "actual floor ray grid")
	var outside: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(11, 2, 0), Vector3(11, -2, 0), 1))
	check(outside.is_empty(), "no collision beyond controlled floor")
	check(stage.configure(data, true, 45.0), "multiplayer ground adaptation config")
	var layout_continuous := true
	var ground_preserved := true
	for s in range(3):
		var arrays: Array = stage.visual_mesh.mesh.surface_get_arrays(s)
		for i in range(data.surfaces[s].vertices.size()):
			var source := vector(data.surfaces[s].vertices[i])
			var actual: Vector3 = arrays[Mesh.ARRAY_VERTEX][i]
			layout_continuous = layout_continuous and actual.distance_to(stage._layout_point(source)) < 0.0001 and absf(actual.y - source.y) < 0.0001
			if absf(source.x) > 10:
				layout_continuous = layout_continuous and absf(actual.x) > 45
			if absf(source.z) > 10:
				layout_continuous = layout_continuous and absf(actual.z) > 45
			var uv := Vector2(data.surfaces[s].uvs[i][0], data.surfaces[s].uvs[i][1])
			ground_preserved = ground_preserved and arrays[Mesh.ARRAY_TEX_UV][i].distance_to(uv * 4.5 if s == 2 else uv) < 0.0001
	check(layout_continuous, "all static groups share continuousXZ expansion; outer rocks outside play bounds and source heights unchanged")
	check(ground_preserved, "original background UV and ground tiling density retained")
	await physics_frame
	await physics_frame
	for x in [-44.999, -30.0, 0.0, 30.0, 44.999]:
		for z in [-44.999, -30.0, 0.0, 30.0, 44.999]:
			var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, 2, z), Vector3(x, -2, z), 1))
			check(not hit.is_empty() and absf(hit.position.y) < 0.00001, "expanded90m actual collision grid")
	outside = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(45.01, 2, 0), Vector3(45.01, -2, 0), 1))
	check(outside.is_empty(), "no implied full map physics outside90m arena")
	if DisplayServer.get_name() != "headless":
		var environment := WorldEnvironment.new()
		var settings := Environment.new()
		settings.background_mode = Environment.BG_COLOR
		settings.background_color = Color("6e6260")
		environment.environment = settings
		world.add_child(environment)
		var camera := Camera3D.new()
		world.add_child(camera)
		camera.current = true
		camera.fov = 48
		camera.far = 1000
		await capture(camera, Vector3(0, 8, 14), Vector3(0, 0.8, 0), "battle")
		await capture(camera, Vector3(32, 28, 40), Vector3(0, 1, 0), "overview")
	var results := {"checks": checks, "failures": failures, "screenshots": screenshots,
		"scope": "actual Godot static subset; 121 original-source lattice facts and 121 physics rays; no PSP execution/full-map physics claim",
		"elapsed_ms": Time.get_ticks_msec() - started, "renderer": DisplayServer.get_name()}
	var output: String = Output.path("user://stage008_results.json")
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(results, "\t"))
	print(JSON.stringify(results))
	quit(0 if failures.is_empty() else 1)
