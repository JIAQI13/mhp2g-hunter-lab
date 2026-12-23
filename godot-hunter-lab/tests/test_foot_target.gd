extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const Events = preload("res://scripts/attack_events.gd")
var checks := 0
var failures: Array[String] = []
var lab: Node3D

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func spawn(path: String) -> void:
	lab = load("res://main.tscn").instantiate()
	lab.set("foot_glb_path", path)
	root.add_child(lab)
	lab.set_process(false)
	lab.set_physics_process(false)

func touches(p: Vector3) -> bool:
	for volume in lab.training_volumes:
		if Events.volumes_intersect(volume, {"kind":"sphere", "a":p, "radius":0.01}):
			return true
	return false

func exercise(feet: Node3D, fitted := false) -> void:
	check(feet.is_visible_in_tree() and not lab.boar_view._instance.visible, "only feet rendered in training")
	check(not lab.monster.ai_enabled and lab.target_label.text.contains("双足"), "stationary training HUD")
	check(lab.training_volumes.size() == 20, "both feet have separate capsule chains")
	for side in [-1, 1]:
		var foot: Node3D = feet.get_node("Left" if side < 0 else "Right")
		var body: MeshInstance3D = foot.get_node("FootShell")
		var box := body.global_transform * body.get_aabb()
		if fitted:
			check(absf(box.position.y) < 0.01 and box.size.z > 1.9, "study mesh grounded")
			check(body.material_override == null and body.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV] != null,
				"skin UVs, no flat shell override")
			var skin := body.mesh.surface_get_material(0) as StandardMaterial3D
			var studio := body.get_active_material(0) as ShaderMaterial
			check(skin != null and skin.albedo_texture != null and skin.normal_texture != null
				and skin.roughness_texture != null and studio != null
				and studio.get_shader_parameter("pigment") == skin.albedo_texture
				and studio.get_shader_parameter("relief") == skin.normal_texture
				and studio.get_shader_parameter("finish") == skin.roughness_texture, "skin PBR maps in use")
			for i in 5:
				var nail := foot.get_node_or_null("Nail%d" % i) as MeshInstance3D
				var zone: Dictionary = lab.training_volumes[i if side < 0 else i + 10]
				check(nail != null and nail.mesh != null and box.grow(0.03).encloses(nail.global_transform * nail.get_aabb())
					and Events.volumes_intersect(zone, {"kind":"sphere", "radius":0.01,
						"a":nail.global_transform * nail.get_aabb().get_center()}),
					"%s nail %d intersects its own zone" % [foot.name, i])
			continue
		check(absf(box.position.y) < 0.01 and box.size.z > 2.5, "giant foot grounded")
		check(box.get_center().x * side > 0.4, "paired placement")
		check(touches(box.get_center() + Vector3.DOWN * 0.54), "instep can be hit")
		check(touches(Vector3(side * 0.53, 1.3, box.end.z - 0.57)), "ankle can be hit")
	if fitted:
		check(feet.get_node("Left/FootShell").mesh != feet.get_node("Right/FootShell").mesh,
			"both original meshes instead of a mirrored instance")
	else:
		check(not touches(Vector3(0, 1.3, 3.1)), "no invisible wall between ankles")
	check(not touches(Vector3(0, 1.5, 0.8)), "no old boar volume over toes")
	lab.controller.toggle_weapon()
	for i in 70:
		lab.simulation_tick()
	lab.snapshots.append({"held":lab.controller.CIRCLE})
	var hits := []
	for i in 120:
		lab.simulation_tick()
		for event in lab.combat_events:
			if event.event == "hit":
				hits.append(event)
				check(feet.flashing and lab.damage_labels.size() == 1, "foot hit flash and damage indicator")
				if fitted:
					check(feet.get_node("Left/FootShell").material_overlay != null, "visible study hit overlay")
				else:
					check(feet.get_node("Left/FootShell").material_override.get_shader_parameter("hit"),
						"visible legacy shell flash")
	check(hits.size() == 1 and hits[0].target_identity == "training_feet" and lab.combat.target_hp == 464,
		"one sweep costs 36 HP across both feet")
	lab.reset_target()
	check(not feet.flashing and lab.combat.target_hp == 500, "target reset clears feedback")
	if fitted:
		check(feet.get_node("Left/FootShell").material_overlay == null, "reset restores study skin")
	lab.set_hunt_mode(true)
	lab.update_visuals()
	check(not feet.is_visible_in_tree() and lab.boar_view._instance.is_visible_in_tree() and lab.monster.ai_enabled,
		"hunt uses live boar only")
	lab.set_hunt_mode(false)
	lab.update_visuals()
	check(feet.is_visible_in_tree() and not lab.boar_view._instance.visible and not lab.monster.ai_enabled,
		"return to practice")

func fitted_fixture() -> String:
	var node := Node3D.new()
	for side in ["Left", "Right"]:
		var shell := MeshInstance3D.new()
		shell.name = side + "Skin"
		shell.mesh = BoxMesh.new()
		shell.mesh.size = Vector3(0.1, 0.22, 0.25)
		shell.position = Vector3(-0.06 if side == "Left" else 0.06, 0.11, -0.025)
		node.add_child(shell)
		for i in 10:
			var marker := Node3D.new()
			marker.name = side + "Zone%d" % i
			marker.position = shell.position
			marker.scale = Vector3(0.015, 0.06, 0.015)
			node.add_child(marker)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var path := Results.directory().path_join("study_fixture.glb")
	check(DirAccess.make_dir_recursive_absolute(Results.directory()) == OK
		and doc.append_from_scene(node, state) == OK and doc.write_to_filesystem(state, path) == OK, "make paired GLB fixture")
	node.free()
	return path

func run() -> void:
	spawn("user://missing-foot-target.glb")
	check(lab.get("foot_target") == null and lab.boar_view._instance.is_visible_in_tree()
		and lab.training_volumes == lab.hunt.monster_volumes(lab.monster.state), "missing file falls back to boar")
	lab.free()
	var folder := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character")
	var path := folder.path_join("foot-target.glb")
	var local := FileAccess.file_exists(path)
	if not local and not "--require-feet" in OS.get_cmdline_user_args():
		# Use the loader even in a clean clone, without depending on personal assets.
		var node := Node3D.new()
		var mesh := MeshInstance3D.new()
		mesh.name = "FootShell"
		mesh.mesh = BoxMesh.new()
		mesh.mesh.size = Vector3(0.09, 0.14, 0.23)
		mesh.position = Vector3(0.008, 0.07, 0.065)
		node.add_child(mesh)
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		path = Results.directory().path_join("fixture.glb")
		check(DirAccess.make_dir_recursive_absolute(Results.directory()) == OK
			and doc.append_from_scene(node, state) == OK and doc.write_to_filesystem(state, path) == OK, "make GLB fixture")
		node.free()
	spawn(path)
	var feet: Node3D = lab.get("foot_target")
	check(feet != null, "load the paired foot target")
	if feet != null:
		exercise(feet)
	lab.free()
	spawn(fitted_fixture())
	check(lab.foot_target != null and lab.training_volumes.size() == 20
		and lab.foot_target.get_node("Left/FootShell").material_override == null, "load both fixture meshes and zones")
	lab.free()
	var study := FileAccess.file_exists(folder.path_join("foot-study.glb"))
	if study or "--require-study" in OS.get_cmdline_user_args():
		spawn(folder.path_join("foot-study.glb"))
		feet = lab.get("foot_target")
		var loaded := feet != null and feet.has_node("Left/Nail0")
		check(loaded, "explicit fitted study remains selectable alongside the moving rig")
		if loaded:
			exercise(feet, true)
		lab.free()
	var ok := Results.write("foot_target_results.json", {"local_model":local,"study":study,"checks":checks,"failures":failures})
	quit(0 if ok and failures.is_empty() else 1)
