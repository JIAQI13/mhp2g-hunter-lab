extends SceneTree

var lab: Node3D
var checks: Array[String] = []
var failures: Array[String] = []
var captures: Array[String] = []
var history: Array[Dictionary] = []
var directory: String
var metrics: Dictionary = {}
var overview_focus: Variant = null
var overview_angle := 1.15
var natural_key := 0
var natural_attack := false
var natural_attack_ticks := 0
var player_head_hit := false
var held_keys: Dictionary = {}

func _initialize() -> void:
	directory = preload("res://tests/result_output.gd").path("res://tests/giant_p1_view_results.json").get_base_dir()
	_run.call_deferred()

func check(label: String, ok: bool) -> void:
	checks.append(label)
	if not ok:
		failures.append(label)
		print("ASSERT FAIL: ",label)

func capture(label: String) -> void:
	await focus_window()
	lab._update_camera()
	if overview_focus is Vector3:
		lab.camera.position = overview_focus + Vector3(sin(overview_angle)*cos(.5),sin(.5),cos(overview_angle)*cos(.5))*lab.camera_distance
		lab.camera.look_at(overview_focus)
	lab._update_hud()
	await process_frame
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var path := directory.path_join(label+".png")
	root.get_texture().get_image().save_png(path)
	captures.append(ProjectSettings.globalize_path(path))

func focus_window() -> void:
	if DisplayServer.get_name() != "headless" and not DisplayServer.window_is_focused():
		DisplayServer.window_move_to_foreground()
		await process_frame

func key(code: int, down: bool) -> void:
	await focus_window()
	if down:
		held_keys[code] = true
	else:
		held_keys.erase(code)
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	await process_frame

func step(quiet: bool = false) -> void:
	await focus_window()
	# Native focus loss can release a held synthetic key between display frames.
	for code in held_keys:
		if code in [KEY_W,KEY_A,KEY_S,KEY_D,KEY_J,KEY_K,KEY_SHIFT] and not Input.is_physical_key_pressed(code):
			var event := InputEventKey.new()
			event.keycode = code
			event.physical_keycode = code
			event.pressed = true
			Input.parse_input_event(event)
	var inputs: Dictionary = {}
	if quiet:
		for i in range(1,16): inputs[i] = {"move":Vector3.ZERO}
		var raw: Dictionary = lab.input_snapshot()
		if not lab.input_edges.is_empty(): raw.held = lab.input_edges.pop_front()
		inputs[0] = raw
	lab.advance_tick(inputs)
	history.append_array(lab.session.events.duplicate(true))
	await process_frame

func _run() -> void:
	lab = load("res://giant_boar_lab.tscn").instantiate()
	root.add_child(lab)
	lab.set_process(false)
	await step()
	check("default full original scene 1controller15bots",lab.selected == 0 and lab.hunter_views.size() == 16 and not lab.reduced)
	check("pillar matching circle dimensions and original stone texture",is_equal_approx(lab.pillar.mesh.top_radius,GiantHuntSession.PILLAR_RADIUS) and is_equal_approx(lab.pillar.position.y,lab.pillar.mesh.height*.5) and lab.pillar.material_override.albedo_texture != null)
	check("mud derives source head skin not invented rear anchor",lab.session.mud_local_offset.length() > .05 and lab.mud_armor.visible)
	check("mud overlay uses actual head scalp triangles, not floating sphere",lab.session.mud_patch.size() >= 12 and lab.mud_armor.mesh is ArrayMesh and lab.mud_fragments.size() == 8)
	var source_frame: float = lab.boar_animator.tracks[0].currentframe
	lab._sync_views(false)
	lab._sync_views(false)
	check("view only reads boss pose, never advances or selects source clip",lab.boar_animator.tracks[0].currentframe == source_frame)
	await capture("default_startup")
	for yaw in [0.0,PI*.5,PI,-PI*.5]:
		lab.session.monster.direction = Vector3.BACK.rotated(Vector3.UP,yaw)
		lab._sync_views(false)
		var bone: Transform3D = lab.boar_animator.world_pose[11]
		var expected: Vector3 = lab.boar_view.global_transform * (bone.origin*.01+Vector3.UP*lab.boar_view.lift)
		check("actual source head world volume yaw%.2f" % yaw,lab.session.head_volume().a.distance_to(expected) < .001)
		var forehead: Transform3D = lab.boar_animator.world_pose[10]
		var mud_expected: Vector3 = lab.boar_view.global_transform * (forehead.origin*.01+Vector3.UP*lab.boar_view.lift+forehead.basis*lab.session.mud_local_offset*.25)
		check("actual skin-following mud yaw%.2f" % yaw,lab.mud_armor.position.distance_to(mud_expected) < .001)
		var skin_head := 0
		var nearest_mud := INF
		var volume: Dictionary = lab.session.head_volume()
		for surface in lab.boar_view.vertices:
			for point in surface:
				var skin: Vector3 = lab.boar_view.global_transform * (point + Vector3.UP * lab.boar_view.lift)
				if GiantHuntSession.segment_distance(skin,volume.a,volume.b) <= volume.radius: skin_head += 1
				nearest_mud = minf(nearest_mud,skin.distance_to(lab.mud_armor.position))
		check("head capsule intersects actual skin not a ghost yaw%.2f" % yaw,skin_head >= 20 and nearest_mud < 1.0)
	lab.session.reset()
	# One legal controlled spawn beside/behind the rock; boss, armor and timers untouched.
	var player: Dictionary = lab.session.players[0]
	player.position = lab.session.obstacle_position + Vector3(-3,0,2).rotated(Vector3.UP,1.15)
	var to_boss: Vector3 = lab.session.monster.position-player.position
	player.yaw = atan2(to_boss.x,to_boss.z)
	lab.session._bind_controller()
	lab.session._lock_target()
	lab.session.monster.direction = lab.session.monster.locked_direction
	lab._sync_views(false)
	var stages: Dictionary = {}
	var special_active: Dictionary = {}
	var tusk_distance := 0.0
	# Default rules/input only: no force bits, target relocation or HP/armor writes.
	for i in range(2300):
		await _natural_player_input()
		await step()
		for event in lab.session.events:
			if event.event == "hunter_hit" and event.identity == 0 and event.target_region == "HEAD":
				player_head_hit = true
		var phase: String = lab.session.monster.phase
		if phase == "brake" and not stages.has("natural_brake"):
			check("braking warns locked return direction before second launch",lab.telegraph.visible and is_equal_approx(lab.telegraph.rotation.y,atan2(lab.session.monster.locked_direction.x,lab.session.monster.locked_direction.z)))
		var label := ""
		if phase == "wall_stagger" and lab.session.monster.remaining == 100: label = "natural_wall_mud"
		if phase == "break_recovery" and lab.session.monster.remaining == 76: label = "natural_break"
		if player_head_hit and not stages.has("natural_player_head"): label = "natural_player_head"
		if phase == "brake": label = "natural_brake"
		if phase == "second_charge": label = "natural_second_leg"
		if phase == "second_windup": label = "natural_return_telegraph"
		if lab.session.special.kind == "slam" and lab.session.special.stage == "ascent" and lab.session.special.origin.y > 6: label = "natural_slam_flight"
		if lab.session.special.kind == "slam" and lab.session.special.stage == "locked": label = "natural_air_lock"
		if lab.session.special.stage == "active":
			label = "natural_"+lab.session.special.kind+"_active"
			special_active[lab.session.special.kind] = true
		if lab.session.special.kind == "tusk" and lab.session.special.stage == "windup" and lab.session.special.age == 15: label = "natural_tusk_windup"
		if lab.session.special.projectile.get("active",false):
			tusk_distance = maxf(tusk_distance,lab.session.special.projectile.distance)
			if lab.session.special.projectile.distance >= 2: label = "natural_tusk_flight"
		if not label.is_empty() and not stages.has(label):
			stages[label] = lab.session.tick_id
			# Optional mechanism overview only, not the unchanged default player camera.
			var air: bool = lab.session.special.airborne()
			lab.camera_distance = 34 if air else 18
			overview_focus = Vector3(lab.session.monster.position.x, 8 if air else 2, lab.session.monster.position.z)
			if lab.session.special.kind in ["laser","tusk"]:
				var direction: Vector3 = lab.session.special.shot_direction
				overview_angle = atan2(direction.x,direction.z) + PI*0.5
				overview_focus = lab.session.special.mouth() + direction*3.0
				lab.camera_distance = 18 if lab.session.special.kind == "laser" else 12
			await capture(label)
			overview_focus = null
			overview_angle = 1.15
			lab.reset_camera()
		if special_active.size() == 4 and stages.has("natural_second_leg") and (stages.has("natural_tusk_flight") or lab.session.special.kind.is_empty()): break
	check("natural rendered driver wall break brake second-leg",stages.has("natural_wall_mud") and stages.has("natural_break") and stages.has("natural_brake") and stages.has("natural_second_leg"))
	check("natural real player moves and sword hits head before permanent break",player_head_hit)
	check("natural four specials reach actual active stage",special_active.size() == 4)
	check("natural visible tooth actually travels bounded distance",tusk_distance >= 2 and tusk_distance <= lab.session.special.moves.tusk.range)
	check("one mud hide and permanent actual head weakpoint",lab.session.breaks == 1 and not lab.mud_armor.visible and lab.session.armor_broken)
	metrics.natural = {"stages":stages,"active_specials":special_active,"ticks":lab.session.tick_id,"hp":lab.session.players[0].hp,"boss_hp":lab.session.monster.hp,"tusk_distance":tusk_distance,"controlled_spawn":"one legal player position before tick0; no boss/armor/timer writes during combat"}
	metrics.natural_player_head_contacts = history.filter(func(event): return event.event == "hunter_hit" and event.identity == 0 and event.get("target_region") == "HEAD")
	check("real player head hit precedes break and retains source shape provenance",stages.get("natural_player_head",99999) < stages.get("natural_break",-1) and not metrics.natural_player_head_contacts.is_empty() and metrics.natural_player_head_contacts[0].has("shape_source"))
	await _weapon_fixture(true)
	await _weapon_fixture()
	var file := FileAccess.open(directory.path_join("giant_p1_view_results.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"checks":checks,"failures":failures,"metrics":metrics,"screenshots":captures},"\t"))
	print("GIANT P1 VIEW ",checks.size()," checks / ",failures.size()," failures; ",JSON.stringify(metrics))
	lab.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _natural_player_input() -> void:
	var move_key := 0
	var attack := false
	var p: Dictionary = lab.session.players[0]
	var controller: HunterController = lab.session.local_controller
	if not player_head_hit and p.mode == "ground" and lab.session.monster.phase == "wall_stagger":
		var toward: Vector3 = lab.session.head_volume().a - p.position
		toward.y = 0
		if toward.length() > 1.8 and not natural_attack:
			var rock: Vector3 = lab.session.obstacle_position
			if GiantHuntSession.segment_distance(rock,p.position,p.position+toward) < 1.9:
				var side: Vector3 = Vector3(lab.session.monster.direction.z,0,-lab.session.monster.direction.x)
				if side.dot(p.position-rock) < 0: side = -side
				toward = rock + side*2.8 - p.position
			var local := toward.rotated(Vector3.UP,-lab.camera_angle)
			move_key = (KEY_D if local.x > 0 else KEY_A) if absf(local.x) > absf(local.z) else (KEY_S if local.z > 0 else KEY_W)
		elif natural_attack or not controller.is_recovering():
			if natural_attack_ticks < 25:
				attack = true
				natural_attack_ticks += 1
			elif controller.state.charge == 0 and controller.observable_action() == "locomotion_or_idle":
				natural_attack_ticks = 0
	if natural_key != move_key:
		if natural_key != 0: await key(natural_key,false)
		if move_key != 0: await key(move_key,true)
		natural_key = move_key
	if natural_attack != attack:
		await key(KEY_J,attack)
		natural_attack = attack

func _weapon_fixture(broken: bool = false) -> void:
	if not broken:
		lab.session.reset()
	else:
		check("weakpoint fixture retains naturally broken armor without writes",lab.session.armor_broken and lab.session.armor_hp == 0 and lab.session.breaks == 1)
		lab.session.cancel_charge()
	lab.session.monster.phase = "recover"
	lab.session.monster.remaining = 10000
	lab.session.obstacle_position = Vector3(40,0,40)
	for i in range(1,16): lab.session.players[i].position = Vector3(30,0,30)
	if not lab.session.local_controller.is_drawn():
		await key(KEY_Q,true)
		await step(true)
		await key(KEY_Q,false)
	for i in range(120): await step(true)
	await key(KEY_J,true)
	var charged := false
	for i in range(220):
		await step(true)
		if lab.session.local_controller.state.charge >= 80:
			charged = true
			break
	check("actual J event reaches source level3 without state force",charged)
	# Environment fixture only: put the source downed head in the real sword path.
	lab.session.monster.phase = "wall_stagger"
	lab.session.monster.remaining = 120
	var player_yaw: float = lab.session.players[0].yaw
	var boss_yaw := player_yaw + PI
	lab.session.monster.direction = Vector3.BACK.rotated(Vector3.UP,boss_yaw)
	lab.session._step_boss_pose(false)
	for i in range(25): lab.session.boss_animator.tick(2)
	lab.session._step_boss_pose(false)
	var p: Vector3 = lab.session.players[0].position
	var local: Vector3 = lab.session.head_local.origin.rotated(Vector3.UP,boss_yaw)
	var offset := Vector3(.25,0,1.2).rotated(Vector3.UP,player_yaw)
	lab.session.monster.position = Vector3(p.x+offset.x-local.x,0,p.z+offset.z-local.z)
	lab._sync_views(false)
	history.clear()
	metrics.head_fixture = {"head":str(lab.session.head_volume()),"player":str(p),"bone10":str(lab.boar_animator.world_pose[10].origin),"bone11":str(lab.boar_animator.world_pose[11].origin)}
	print("HEAD FIXTURE ",JSON.stringify(metrics.head_fixture))
	await capture("fixture_weakpoint_J_head_before" if broken else "fixture_actual_J_head_before")
	await key(KEY_J,false)
	for i in range(85): await step(true)
	var hits: Array[Dictionary] = history.filter(func(event): return event.event == "hunter_hit" and event.identity == 0 and event.get("record") == 93)
	check("actual weapon AttackEvents head priority one boss hit only",hits.size() == 1 and hits[0].target_region == "HEAD")
	if broken:
		check("real source143 on naturally broken head gains permanent weakpoint and stagger bonus",hits.size() == 1 and hits[0].base_damage == 143 and hits[0].damage == 259 and is_equal_approx(hits[0].multiplier,1.815) and hits[0].part == 0)
		check("real weakpoint hit cannot re-break mud",lab.session.armor_hp == 0 and lab.session.breaks == 1)
		metrics.weapon_weakpoint_contacts = hits
	else:
		check("actual source143 stagger head damage not synthetic damage",hits.size() == 1 and hits[0].base_damage == 143 and hits[0].damage == 143 and hits[0].part == 0)
		check("actual source weapon reduced armor by143 only once",lab.session.armor_hp == GiantHuntSession.ARMOR_HP-143)
		metrics.weapon_head_contacts = hits
	await capture("fixture_weakpoint_J_head_hit" if broken else "fixture_actual_J_head_hit")
	check("controlled HP remains source owner mirror",lab.session.players[0].hp == lab.session.local_controller.state.hp)
