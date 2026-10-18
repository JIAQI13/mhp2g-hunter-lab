extends SceneTree

const Animator = preload("res://scripts/hunter_animator.gd")
const View = preload("res://scripts/hunter_view.gd")
const Output = preload("res://tests/result_output.gd")
var checks: int = 0
var failures: int = 0
var max_error: float = 0.0
var captures: Array[String] = []

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		if failures <= 20:
			push_error("ASSERT FAIL: " + label)

func _init() -> void:
	call_deferred("_run")

func sample(animator: HunterAnimator, primary: int, time: float) -> void:
	check(animator.set_animation(primary,0,0), "original two-track clip %d" % primary)
	for track in animator.tracks:
		track.currentframe = time
	animator.tick(0)

func _run() -> void:
	var started: int = Time.get_ticks_usec()
	var animator = Animator.new()
	check(animator.load_data(), "unchanged original hunter animator data loads")
	if animator.data.is_empty():
		quit(1)
		return
	sample(animator,1,0)
	var view = View.new()
	root.add_child(view)
	check(view.configure(animator), "seven actual textures and original CPU skin configure")
	if view.appearance.is_empty():
		view.free()
		quit(1)
		return
	var before: Dictionary = animator.data.duplicate(true)
	var data: Dictionary = view.appearance
	check(data.validation.vertices == 3416 and data.validation.triangles == 3032, "all seven source geometry counts")
	check(PackedInt32Array(data.selection.pack_ids) == PackedInt32Array([1877,2027,2059,2589,2927,3086,3389]), "numbered combination, no invented set name")
	var source_vertices: int = 0
	var source_triangles: int = 0
	for part in data.parts:
		check(part.source.sha1.length() == 40 and part.source.sha256.length() == 64, "source identity metadata")
		check(ResourceLoader.exists(part.texture.path,"Texture2D"), "real PNG import exists")
		var texture: Texture2D = load(part.texture.path)
		check(texture.get_width() == 64 and texture.get_height() == 64, "original 64x64 texture")
		for surface in part.surfaces:
			source_vertices += surface.vertices.size()
			source_triangles += surface.indices.size()/3
			for row in surface.vertices:
				var total: float = 0.0
				for influence in row:
					check(int(influence.bone) == int(part.mapped_bones[int(influence.source_bone)]), "source runtime116 mapped at producing boundary")
					check(float(influence.weight)*128.0 == floor(float(influence.weight)*128.0), "GE /128 weights, not /255")
					total += influence.weight
				check(total == 1.0, "exact unit nonzero weights")
	check(source_vertices == 3416 and source_triangles == 3032, "parsed geometry totals")
	var min_y: float = INF
	for s in range(view.vertices.size()):
		if int(view._surfaces[s].part) < 6:
			for point in view.vertices[s]:
				min_y = minf(min_y, point.y)
	check(absf(min_y+view.lift) < 0.00001, "source mesh standing lift applied once")
	view.hand_grip_adjustment = false
	var sample_count: int = 0
	for golden in data.producer_goldens:
		sample(animator,int(golden.primary),float(golden.time))
		var clocks: Array = animator.tracks.duplicate(true)
		view.update_pose(animator,true)
		check(animator.tracks == clocks, "view does not advance or reinterpret animation clocks")
		for pose in animator.world_pose + view.weapon_pose:
			check(pose.origin.is_finite() and pose.basis.is_finite(), "parent-first original body/weapon hierarchy finite")
		for expected in golden.samples:
			var surface_id: int = int(expected.surface)
			for p in range(int(expected.part)):
				surface_id += data.parts[p].surfaces.size()
			var actual: Vector3 = view.vertices[surface_id][int(expected.vertex)]
			var error: float = actual.distance_to(View._vector(expected.position)*0.01)
			max_error = maxf(max_error,error)
			check(error < 0.00004,"real current*original inverse producer golden")
			sample_count += 1
		for surface in view.vertices:
			for point in surface:
				check(point.is_finite(), "all posed source mesh vertices finite")
	check(data.producer_goldens.size() == 12, "stand/crouch/roll/dive/charge/attack producer coverage")
	view.hand_grip_adjustment = true
	var cases: Array = [[1001,0,"drawn_idle",true],[1,0,"stand",false],[8,10,"crouch",false],[28,12,"roll",false],
		[47,8,"dive",false],[1401,56,"charge1",true],[1431,24,"charge2",true],
		[1420,50,"charge3",true],[1428,24,"release",true],[1404,16,"guard",true],
		[1405,22,"vertical",true],[1406,30,"sweep",true],[1407,30,"upswing",true]]
	for entry in cases:
		sample(animator,entry[0],entry[1])
		# The controller enters clip47 with actor Y += 100 source units. The view
		# consumes that actor transform separately; bone root remains cleared once.
		view.sync_transform({"position":Vector3(0,100,0) if entry[2] == "dive" else Vector3.ZERO,"yaw":0})
		view.update_pose(animator,entry[3])
		if entry[3]:
			check(view.weapon_pose.size() == 4 and view.grip_error < 0.000001, "drawn own four-bone weapon grip at actual animated hand")
		if "--capture" in OS.get_cmdline_user_args():
			await capture(view,entry[2])
	var state: Dictionary = {"position":Vector3(100,0,-200),"yaw":16384,"flags410":8,"hard":1}
	view.sync(state,animator,false)
	check(view.position == Vector3(1,0,-2) and absf(view.rotation.y-PI/2.0)<0.000001, "actor translation and yaw apply once")
	check(not view._instances[6].visible and view._materials[0].emission_enabled,"weapon visibility and hit flash integration")
	view.set_weapon_visible(true)
	view.set_hit_flash(false)
	check(view._instances[6].visible and not view._materials[0].emission_enabled,"feedback clears")
	check(animator.data == before,"appearance never edits original animation/source data")
	var malformed: Dictionary = data.duplicate(true)
	malformed.parts[0].surfaces[0].vertices[0][0].bone = 999
	check(not View._valid_data(malformed),"unknown skin mapping fails closed")
	malformed = data.duplicate(true)
	malformed.parts[0].surfaces[0].vertices[0][0].weight = 0.7
	check(not View._valid_data(malformed),"nonunit weights fail closed")
	var report: Dictionary = {"checks":checks,"failures":failures,"producer_poses":data.producer_goldens.size(),
		"producer_vertex_samples":sample_count,"vertices":source_vertices,"triangles":source_triangles,
		"surfaces":view._surfaces.size(),"max_error_display_units":max_error,"captures":captures,
		"elapsed_seconds":float(Time.get_ticks_usec()-started)/1000000.0,
		"limits":["Original assets/word-producer math verified, not PSP runtime/GE float24 conformance.",
		"Drawn rigid hand binding and back-mount sheath are display adaptations, not original dynamic attachment.",
		"CPU/process-family peak memory/token baseline not measured."]}
	var output := FileAccess.open(Output.path("res://tests/hunter_appearance_results.json"),FileAccess.WRITE)
	output.store_string(JSON.stringify(report,"\t")+"\n")
	print("HUNTER APPEARANCE TESTS "+JSON.stringify(report))
	view.free()
	quit(0 if failures==0 else 1)

func capture(view: HunterView,label: String) -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(3.0,2.3,4.0)
	camera.look_at(Vector3(0,0.95,0))
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 4.4
	camera.current = true
	var light := DirectionalLight3D.new()
	root.add_child(light)
	light.rotation_degrees = Vector3(-45,-30,0)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(0.12,0.14,0.17)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = 0.7
	root.add_child(environment)
	var plane := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(6,6)
	plane.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.23,0.27,0.30)
	plane.material_override = material
	root.add_child(plane)
	await process_frame
	await RenderingServer.frame_post_draw
	var path: String = Output.path("res://tests/hunter_%s.png" % label)
	check(root.get_texture().get_image().save_png(path)==OK,"native isolated GPU screenshot "+label)
	captures.append(path)
	camera.free()
	light.free()
	environment.free()
	plane.free()
