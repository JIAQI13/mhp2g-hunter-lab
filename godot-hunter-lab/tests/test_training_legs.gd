extends SceneTree

const Results = preload("res://tests/results_writer.gd")
var lab: Node3D
var checks := 0
var failures: Array[String] = []
var measures := {}

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func tap(code: int) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	event = event.duplicate()
	event.pressed = false
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func bone(rig: Skeleton3D, joint: String) -> Vector3:
	return rig.global_transform * rig.get_bone_global_pose(rig.find_bone(joint)).origin

func appearance(rig: Skeleton3D, body: MeshInstance3D) -> void:
	var original := body.mesh.surface_get_material(0) as StandardMaterial3D
	var studio := body.get_active_material(0) as ShaderMaterial
	check(original != null and studio != null and studio.shader == preload("res://scripts/foot_study.gdshader")
			and studio.get_shader_parameter("pigment") == original.albedo_texture
			and studio.get_shader_parameter("illustrated") == true, "same study pigment and illustrated lighting")
	var skin := AABB()
	var arrays := body.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var mask = arrays[Mesh.ARRAY_COLOR]
	var pelvis := rig.get_bone_global_rest(rig.find_bone("pelvis")).affine_inverse()
	var ankle_uv := {}
	var upper := 0
	var transition := 0
	for i in vertices.size():
		var v := vertices[i]
		skin = skin.expand(v)
		if v.y > 0.09 and v.y < 0.23:
			ankle_uv[arrays[Mesh.ARRAY_TEX_UV][i]] = true
		if mask == null:
			continue
		var weight: float = mask[i].a
		if v.y <= 0.30:
			check(weight == 0.0, "retain original foot and lower shin textures")
		if (pelvis * v).x >= -0.20:
			upper += 1
			check(weight == 1.0, "no baked fabric in upper skin")
		if weight > 0.0 and weight < 1.0:
			transition += 1
	check(upper > 0 and transition > 0, "rest-space blend above the knee")
	var probes = studio.get_shader_parameter("ankle_uv")
	check(probes is PackedVector2Array and probes.size() == 4, "two pigment samples per ankle")
	if probes is PackedVector2Array:
		for uv in probes:
			check(ankle_uv.has(uv), "pigment must come from an original ankle UV")
	check(skin.end.y > 0.8, "one continuous skin material above the knee")
	var jewels := {"Chain":0, "Pearls":0}
	var nails := 0
	for part in rig.find_children("*", "MeshInstance3D", true, false):
		if part == body:
			continue
		var label := String(part.get_meta("study_material", ""))
		if label in jewels:
			var material := part.get_active_material(0) as ShaderMaterial
			check(material != null and material.get_shader_parameter("jewelry") == true, "studio " + label)
			jewels[label] += 1
		else:
			for surface in part.mesh.get_surface_count():
				var material := part.get_active_material(surface) as ShaderMaterial
				if material and material.get_shader_parameter("nail") == true:
					nails += 1
	check(jewels == {"Chain":2, "Pearls":2}, "a complete pearl anklet on each ankle")
	check(nails == 20, "nail and fold material on every toe")

func exercise(feet: Node3D, rig: Skeleton3D) -> void:
	var body := rig.get_node("Fitted body") as MeshInstance3D
	var height := body.get_aabb().size.y
	check(body.skin != null and height > 0.89 and height < 1.2, "skinned waist-to-ground mesh")
	check(not rig.has_node("head/Teeth") and rig.find_bone("ball_l") >= 0, "only lower body displayed")
	check(lab.hud.position.y + lab.hud.get_combined_minimum_size().y <= lab.target_label.position.y,
			"target controls must not overlap the HP readout")
	appearance(rig, body)
	check(lab.training_volumes.size() == 36 and lab.training_volumes == feet.volumes(), "moving foot and leg zones")
	var start := bone(rig, "pelvis")
	var heel := bone(rig, "foot_r")
	var frozen: Array = lab.training_volumes.duplicate(true)
	var last := start
	check(lab.distance < 9.0 and lab.camera.is_position_in_frustum(heel), "start in hunter follow view")
	tap(KEY_C)
	check(lab.distance > 12.0, "C opts into overview")
	for i in 600:
		lab.simulation_tick()
		check(lab.training_volumes == feet.volumes(), "tick %s: stale hurt geometry" % i)
		var current := bone(rig, "pelvis")
		check(last.distance_to(current) < 0.13, "tick %s: jump at clip boundary" % i)
		last = current
		if i % 30 == 29:
			lab.update_visuals()
			for point in [current + Vector3.UP * 1.5, bone(rig, "bigtoe_02_l"), bone(rig, "bigtoe_02_r"), lab.actor.position]:
				check(lab.camera.is_position_in_frustum(point), "overview framing at %d: %s" % [i,point])
		if i == 29:
			measures["shift_m"] = current.distance_to(start)
			check(current.distance_to(start) > 0.05 and frozen != lab.training_volumes, "weight moves both pose and zones")
		if i == 179:
			measures["ankle_rise_m"] = bone(rig, "foot_r").y - heel.y
			check(measures.ankle_rise_m > 0.1, "right heel rises")
	check(start.distance_to(last) < 0.0001 and lab.controller.state.hp == 100, "five loops return to rest without attacking")
	tap(KEY_N)
	check(lab.target_label.text.contains("重心") and not lab.target_label.text.contains("轮播"), "N locks first motion")
	for i in 30:
		lab.simulation_tick()
	tap(KEY_P)
	var paused: Array = lab.training_volumes.duplicate(true)
	for i in 15:
		lab.simulation_tick()
	check(lab.target_label.text.contains("暂停") and paused == lab.training_volumes, "pause only the target")
	tap(KEY_P)
	lab.simulation_tick()
	check(paused != lab.training_volumes, "resume motion")
	tap(KEY_N)
	for i in 70:
		lab.simulation_tick()
	var previous := bone(rig, "foot_r")
	check(previous.y > heel.y + 0.5, "reach high heel before manual switch")
	tap(KEY_N)
	check(previous == bone(rig, "foot_r"), "switch does not snap the ankle to the floor")
	for i in 10:
		lab.simulation_tick()
		var current := bone(rig, "foot_r")
		check(current.distance_to(previous) < 0.13, "smooth return at tick %d" % i)
		previous = current
	check(lab.target_label.text.contains("张趾") and previous.distance_to(heel) < 0.001, "new loop starts grounded")
	for label in ["蜷趾", "站立", "轮播"]:
		tap(KEY_N)
		check(lab.target_label.text.contains(label), "select " + label)
	tap(KEY_C)
	lab.update_visuals()
	check(lab.distance < 9.0 and lab.camera.is_position_in_frustum(bone(rig, "ball_r")), "switch to foot camera")
	tap(KEY_C)
	check(lab.distance > 12.0, "restore full camera")
	tap(KEY_R)
	check(lab.training_volumes == frozen, "reset rewinds pose and collision")
	lab.controller.toggle_weapon()
	for i in 70:
		lab.simulation_tick()
	lab.snapshots.append({"held":lab.controller.CIRCLE})
	for i in 120:
		lab.simulation_tick()
		if lab.target_flash > 0:
			check(body.material_overlay != null, "visible hit feedback")
	check(lab.combat.hits == 1 and lab.combat.target_hp == 464, "one sweep, one shared HP pool")
	lab.set_hunt_mode(true)
	check(not feet.visible and lab.boar_view._instance.visible, "hunt only shows the boar")
	lab.set_hunt_mode(false)
	check(feet.visible and lab.training_volumes == frozen, "practice restores the moving rig")

func run() -> void:
	var path := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character/Footsie-2.glb")
	var installed := FileAccess.file_exists(path)
	lab = load("res://main.tscn").instantiate()
	root.add_child(lab)
	lab.set_physics_process(false)
	lab.set_process(false)
	var args := OS.get_cmdline_user_args()
	if "--target=boar" in args and not "--require-legs" in args:
		check(lab.foot_target == null and lab.boar_view._instance.visible, "boar override")
	elif installed or "--require-legs" in args:
		var feet: Node3D = lab.foot_target
		var rigs := feet.find_children("*", "Skeleton3D", true, false) if feet else []
		check(rigs.size() == 1, "default target should load the local skinned lower body")
		if rigs.size() == 1:
			exercise(feet, rigs[0])
	else:
		check(lab.training_volumes.size() > 0, "missing private model leaves training playable")
	lab.free()
	var ok := Results.write("training_legs_results.json", {"installed":installed, "checks":checks, "failures":failures, "measures":measures})
	quit(0 if ok and failures.is_empty() else 1)
