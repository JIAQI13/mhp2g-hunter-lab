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

func exercise(feet: Node3D) -> void:
	check(feet.is_visible_in_tree() and not lab.boar_view._instance.visible, "only feet rendered in training")
	check(not lab.monster.ai_enabled and lab.target_label.text.contains("双足"), "stationary training HUD")
	check(lab.training_volumes.size() >= 8, "both feet have separate capsule chains")
	for side in [-1, 1]:
		var body: MeshInstance3D = feet.get_node(("Left" if side < 0 else "Right") + "/FootShell")
		var box := body.global_transform * body.get_aabb()
		check(absf(box.position.y) < 0.01 and box.size.z > 2.5, "giant foot grounded")
		check(box.get_center().x * side > 0.4, "paired placement")
		check(touches(box.get_center() + Vector3.DOWN * 0.54), "instep can be hit")
		check(touches(Vector3(side * 0.53, 1.3, box.end.z - 0.57)), "ankle can be hit")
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
	check(hits.size() == 1 and hits[0].target_identity == "training_feet" and lab.combat.target_hp == 464,
		"one sweep costs 36 HP across both feet")
	lab.reset_target()
	check(not feet.flashing and lab.combat.target_hp == 500, "target reset clears feedback")
	lab.set_hunt_mode(true)
	lab.update_visuals()
	check(not feet.is_visible_in_tree() and lab.boar_view._instance.is_visible_in_tree() and lab.monster.ai_enabled,
		"hunt uses live boar only")
	lab.set_hunt_mode(false)
	lab.update_visuals()
	check(feet.is_visible_in_tree() and not lab.boar_view._instance.visible and not lab.monster.ai_enabled,
		"return to practice")

func run() -> void:
	spawn("user://missing-foot-target.glb")
	check(lab.get("foot_target") == null and lab.boar_view._instance.is_visible_in_tree()
		and lab.training_volumes == lab.hunt.monster_volumes(lab.monster.state), "missing file falls back to boar")
	lab.free()
	var path := OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS).path_join("games/character/foot-target.glb")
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
	var ok := Results.write("foot_target_results.json", {"local_model":local,"checks":checks,"failures":failures})
	quit(0 if ok and failures.is_empty() else 1)
