extends SceneTree

const Output = preload("res://tests/result_output.gd")
var lab: Node3D
var checks: int = 0
var failures: Array[String] = []
var captures: Array[String] = []
var started: int
var capture_mode: bool

func _initialize() -> void:
	started = Time.get_ticks_usec()
	capture_mode = "--capture" in OS.get_cmdline_user_args()
	call_deferred("run")

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures.append(label)
		push_error("ASSERT FAIL: " + label)

func step(held: int = 0, mag: int = 0, direction: int = 0) -> Dictionary:
	var p: int = lab.controller.state.ticks
	var m: int = lab.monster.state.ticks
	var skins: int = lab.hunter_skin_updates
	var result: Dictionary = lab.tick_hunt({"held":held,"mag":mag,"direction":direction,"bits":0})
	check(result.ready and lab.controller.state.ticks == p+1 and lab.monster.state.ticks == m+1 and lab.hunter_skin_updates == skins+1,"single paired source tick and hunter skin update")
	check(lab.hunter_view.position.is_equal_approx(lab.controller.state.position*0.01) and lab.boar_view.position.is_equal_approx(lab.monster.state.position*0.01),"both full models follow current simulation owner")
	return result

func frame(name: String) -> void:
	lab.update_visuals()
	if not capture_mode:
		return
	var props: Array[Node3D] = [lab.target_mesh,lab.target_label,lab.danger_marker]
	var visibility: Array[bool] = []
	for prop in props:
		visibility.append(prop.visible)
		if not lab.hunt_mode:
			prop.visible = false
	await process_frame
	RenderingServer.force_draw(false)
	var path: String = Output.path("user://screenshots/"+name+".png")
	var image := root.get_texture().get_image()
	check(not image.is_empty() and image.save_png(path) == OK,"GPU screenshot "+name)
	captures.append(ProjectSettings.globalize_path(path))
	for i in range(props.size()):
		props[i].visible = visibility[i]

func hunter_bounds() -> void:
	var size: Vector2 = root.get_visible_rect().size
	var min_y: float = INF
	for instance in lab.hunter_view._instances:
		check(instance.is_visible_in_tree() and instance.mesh.get_surface_count() > 0,"original part visible with surfaces "+instance.name)
		var bounds: AABB = instance.mesh.get_aabb()
		for corner in range(8):
			var world: Vector3 = instance.global_transform*bounds.get_endpoint(corner)
			var screen: Vector2 = lab.camera.unproject_position(world)
			check(not lab.camera.is_position_behind(world) and screen.x > 0 and screen.x < size.x and screen.y > 0 and screen.y < size.y,"whole hunter/weapon inside viewport")
			min_y = minf(min_y,world.y)
	check(min_y > -0.15,"standing model not offscreen or buried under floor")

func fixture() -> void:
	lab.set_hunt_mode(true)
	lab.reset_hunt()
	lab.monster.ai_enabled = false

func pose(category: int, sub: int, count: int, name: String) -> void:
	check(lab.preview_action(category,sub),"existing source action preview "+name)
	for i in range(count):
		var skin: int = lab.hunter_skin_updates
		lab.simulation_tick()
		check(lab.hunter_skin_updates == skin+1,"training skin once per tick")
	check(lab.hunter_view.weapon_pose.size() == 4 and lab.hunter_view.transform.is_finite(),"original four-bone weapon and finite full model "+name)
	if lab.controller.is_drawn():
		check(lab.hunter_view.grip_error < 0.00001,"owner hand-grip display binding "+name)
	await frame(name)

func copy_runtime(directory: String) -> void:
	var paths: Array[String] = ["project.godot","main.tscn"]
	for folder in ["scripts","tests"]:
		for file in DirAccess.get_files_at("res://"+folder):
			if file.ends_with(".gd") or file.ends_with(".gd.uid"):
				paths.append(folder+"/"+file)
	for file in ["hunter_data.json","bulldrome_data.json","hunter_appearance.json","stage008_data.json","bulldrome_texture.png"]:
		paths.append("assets/"+file)
	for id in [1877,2027,2059,2589,2927,3086,3389]:
		paths.append("assets/hunter_%d.png" % id)
	for index in range(3):
		paths.append("assets/stage008_texture%d.png" % index)
	var imports: Array[String] = []
	for path in paths:
		if path.ends_with(".png"):
			imports.append(path+".import")
	paths.append_array(imports)
	for path in paths:
		var destination: String = directory.path_join(path)
		check(DirAccess.make_dir_recursive_absolute(destination.get_base_dir()) == OK and DirAccess.copy_absolute(ProjectSettings.globalize_path("res://"+path),destination) == OK,"fresh runtime manifest copy "+path)
	print("FRESH RUNTIME COPY: %d files / %d failures; %s; no .godot cache or raw dumps" % [paths.size(),failures.size(),directory])
	quit(0 if failures.is_empty() else 1)

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var copy_index: int = args.find("--runtime-copy")
	if copy_index >= 0 and copy_index+1 < args.size():
		copy_runtime(args[copy_index+1])
		return
	lab = load(ProjectSettings.get_setting("application/run/main_scene")).instantiate()
	root.add_child(lab)
	lab.set_process(false)
	lab.set_physics_process(false)
	await process_frame
	await physics_frame
	check(lab.hunt_mode and lab.hunter_view.appearance.parts.size() == 7,"default scene full original hunter")
	check(not lab.llm.enabled and not lab.llm.has_key() and lab.llm.requests == 0 and lab.llm.config_source == "none","explicit script sandbox never reads default key or requests relay")
	check(not lab.skeleton.is_visible_in_tree() and not lab.debug_geometry.visible and lab.joints.size() == 21,"approximate rods balls sword hidden, diagnostic source nodes preserved")
	lab.debug_toggle.button_pressed = true
	check(lab.skeleton.is_visible_in_tree() and lab.debug_geometry.visible and lab.hunter_view.visible,"explicit debug toggle restores diagnostics without removing original hunter")
	lab.debug_toggle.button_pressed = false
	check(lab.stage_view.data.stage_id == 8 and lab.stage_view.visual_mesh.mesh.get_surface_count() == 3 and not lab.has_node("Ground"),"original static stage replaces generic 200m world")
	var textures: Dictionary = {}
	for material in lab.hunter_view._materials:
		check(material.albedo_texture != null,"every original hunter material textured")
		textures[material.albedo_texture.resource_path] = true
	check(textures.size() == 7,"seven distinct imported source textures")
	for x in [-9.9,0.0,9.9]:
		for z in [-9.9,0.0,9.9]:
			var ray := PhysicsRayQueryParameters3D.create(Vector3(x,2,z),Vector3(x,-2,z),1)
			var hit: Dictionary = lab.get_world_3d().direct_space_state.intersect_ray(ray)
			check(not hit.is_empty() and hit.collider == lab.stage_view.floor_body and absf(hit.position.y) < 0.00001,"stage controlled HITS floor ray")
	lab.update_visuals()
	hunter_bounds()
	await frame("default_battle")
	var skin: int = lab.hunter_skin_updates
	var state: Dictionary = lab.controller.state.duplicate(true)
	var points: PackedVector3Array = lab.hunter_view.vertices[0].duplicate()
	for i in range(8):
		lab.update_visuals()
	check(lab.hunter_skin_updates == skin and lab.controller.state == state and lab.hunter_view.vertices[0] == points,"render does not resample skin or mutate source simulation")
	fixture()
	var spawn: Vector3 = lab.controller.state.position
	for i in range(12):
		step(0,127,16384)
	check(lab.controller.state.position != spawn and lab.controller.state.position.y == 0,"source normal movement over controlled floor")
	lab.reset_hunt()
	check(lab.controller.state.position == lab.hunt.player_spawn and lab.monster.state.position == lab.hunt.monster_spawn,"round restart uses same owner spawns")
	await pose(1,2,5,"greatsword_vertical")
	await pose(1,19,109,"greatsword_charge3")
	check(lab.controller.state.charge >= 90,"source charge reaches third-level release threshold")
	for i in range(15):
		lab.simulation_tick()
	check(lab.controller.state.level == 3,"source release retains charge3 without forced level")
	await frame("greatsword_release")
	await pose(2,3,8,"greatsword_guard")
	await pose(0,28,8,"hunter_roll")
	await pose(0,68,20,"hunter_dive")
	lab.set_hunt_mode(false)
	lab.reset_lab()
	lab.distance = 5.4
	lab.orbit = -0.9
	lab.update_visuals()
	hunter_bounds()
	await frame("hunter_close_textures")
	lab.hunter_view.hand_grip_adjustment = false
	lab.controller.state.flags410 |= 8
	lab.controller.force_action(1,0)
	lab.simulation_tick()
	check(lab.hunter_view.weapon_pose.size() == 4,"source conditional drawn path remains testable without hand adaptation")
	await frame("source_binding_close")
	lab.hunter_view.hand_grip_adjustment = true
	for move in ["laser","tusk","slam"]:
		fixture()
		lab.monster.ai_enabled = true
		lab.distance = 11.5 if move == "slam" else 8.8
		lab.elevation = 0.45 if move == "slam" else 0.28
		lab.controller.state.position = Vector3(0,0,350)
		lab.monster.state.position = Vector3.ZERO
		check(lab.monster.begin_special(move,lab.controller.state.position),"existing original-boar special integration "+move)
		for i in range(240):
			step()
			var special: Dictionary = lab.monster.sandbox_special.snapshot()
			if special.kind == move and (special.stage == "locked" if move == "slam" else special.stage == "active"):
				lab.update_visuals()
				check(lab.special_effect.visible,"special geometry on original stage "+move)
				if move == "slam":
					check(lab.boar_view.position.y > 4.9 and lab.slam_warning.position.y > 0,"actual flying original model and ground warning")
				await frame("helicopter_map" if move == "slam" else move+"_map")
				break
			if i == 239:
				check(false,"special reached captured stage "+move)
	fixture()
	lab.monster.ai_enabled = true
	lab.distance = 5.8
	lab.elevation = 0.28
	lab.controller.state.position = Vector3(0,0,190)
	lab.monster.state.position = Vector3.ZERO
	check(lab.monster.begin_special("laser",lab.controller.state.position),"incoming source-owner fixture")
	for i in range(200):
		var result := step()
		if result.events.any(func(event): return event.event == "player_damage"):
			check(lab.controller.state.hp < 100 and lab.player_flash > 0,"incoming hit flashes full textured hunter without changing HP contract")
			await frame("hunter_hit_close")
			break
		if i == 199:
			check(false,"incoming damage reached")
	var report := {"passed":failures.is_empty(),"checks":checks,"failures":failures,"captures":captures,"elapsed_seconds":(Time.get_ticks_usec()-started)/1000000.0,"peak_static_memory_bytes":OS.get_static_memory_peak_usage(),"limits":["original seven texture packs; armor combination name unknown","four source weapon bones with hand and sheathed display adaptation","stage008 groups6/7/8 only; +/-10m flat HITS collision only","no dynamic terrain fog weather or original renderer claim","LLM integration covered by separate loopback mock regressions, no real relay"]}
	var path: String = Output.path("user://original_scene_results.json")
	var file := FileAccess.open(path,FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t"))
	print("ORIGINAL SCENE: %d checks / %d failures; %.3fs; results=%s" % [checks,failures.size(),report.elapsed_seconds,ProjectSettings.globalize_path(path)])
	lab.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)
