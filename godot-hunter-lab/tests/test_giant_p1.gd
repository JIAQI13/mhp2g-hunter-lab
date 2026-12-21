extends SceneTree

var checks: Array[String] = []
var failures: Array[String] = []
var source := HunterAnimator.new()
var session := GiantHuntSession.new()
var observed: Dictionary = {}

func check(label: String, ok: bool) -> void:
	checks.append(label)
	if not ok:
		failures.append(label)
		print("ASSERT FAIL: ", label)

func fixture() -> void:
	session.reset()
	session.set_controlled(-1)
	session.obstacle_position = Vector3.ZERO
	session.monster.position = Vector3(0, 0, -20)
	session.monster.direction = Vector3.BACK
	session.monster.phase = "charge"
	for p in session.players:
		p.position = Vector3(20, 0, 20)

func _initialize() -> void:
	check("source and session load", source.load_data() and session.configure(source.data.combat,16,1045,source.data))
	var idle_pose := HunterAnimator.new()
	idle_pose.use_shared_data(session.boss_animator.data)
	idle_pose.set_animation(1001,0,0)
	idle_pose.tick(10)
	var idle_head_y: float = idle_pose.world_pose[11].origin.y
	for i in range(12): session._step_boss_pose(true)
	check("windup uses verified1015 lowered head source pose",session.boss_clip == 1015 and session.boss_animator.world_pose[11].origin.y < idle_head_y)
	fixture()
	session.players[0].position = Vector3(0,0,-12)
	session.players[1].position = Vector3(0,0,3)
	session.rush_step(Vector3(0,0,-20),Vector3(0,0,20))
	check("fast front capsule stops exactly at circle contact", is_equal_approx(session.monster.position.z,-6.6) and session.monster.phase == "wall_stagger")
	check("pre-wall player hit, rear player never hit through pillar", session.players[0].hits == 1 and session.players[1].hits == 0)
	var pos: Vector3 = session.monster.position
	session.rush_step(pos,Vector3(0,0,20))
	check("one collision and no repeated timer reset", session.wall_contacts == 1 and session.monster.remaining == 150)
	fixture()
	session.monster.position.x = 3.5
	check("side clear is not a fake clamp hit", not is_finite(session.obstacle_toi(Vector3(3.5,0,-20),Vector3(3.5,0,20))))
	check("near side contact is detected", is_finite(session.obstacle_toi(Vector3(3.3,0,-20),Vector3(3.3,0,20))))
	fixture()
	session._step_boss_pose(false)
	var head: Vector3 = session.head_volume().a
	check("source bone11 head is forward not rear", head.z > session.monster.position.z + 3.0)
	session.monster.direction = Vector3.RIGHT
	var rotated: Vector3 = session.head_volume().a
	check("head volume rotates with source pose", absf(rotated.x-session.monster.position.x-(head.z-session.monster.position.z)) < .001)
	check("one boss target head priority/body remains distinct", session.hurt_volumes()[0].region == "HEAD" and session.hurt_volumes()[1].region == "BODY")
	var hp: int = session.monster.hp
	var applied := session.apply_hunter_damage(session.players[0],143,"HEAD")
	check("143 sourcebase armor multiplier .35 floors50", applied == 50 and session.monster.hp == hp-50 and session.armor_hp == 588)
	session.monster.phase = "wall_stagger"
	session.controlled = 0
	for i in range(5):
		session.apply_hunter_damage(session.players[0],143,"HEAD")
	check("mud break once with 90tick distinct transition", session.armor_broken and session.breaks == 1 and session.monster.phase == "break_recovery" and session.monster.remaining == 90)
	session.monster.phase = "recover"
	check("permanent head x1.65 source143 floors235", session.apply_hunter_damage(session.players[0],143,"HEAD") == 235 and session.breaks == 1)
	session._begin_charge()
	check("postbreak readable shorter windup18", session.monster.remaining == 18)
	fixture()
	session.armor_broken = true
	session.obstacle_position = Vector3(40,0,40)
	session.monster.remaining = 1
	session._step_monster()
	check("first charge ends in brake20", session.monster.phase == "brake" and session.monster.remaining == 20)
	var prior: Vector3 = session.monster.direction
	session._step_monster()
	check("inertial brake turns gradually not instant reversal", prior.dot(session.monster.direction) > .95)
	for i in range(19): session._step_monster()
	check("brake transitions into locked second windup18", session.monster.phase == "second_windup" and session.monster.remaining == 18)
	for i in range(54): session._step_monster()
	check("exactly two finite legs then recover", session.charge_leg == 2 and session.monster.phase == "recover")
	_boundaries()
	_specials()
	_multiplayer_specials()
	_default_run()
	var file := FileAccess.open(preload("res://tests/result_output.gd").path("res://tests/giant_p1_results.json"),FileAccess.WRITE)
	file.store_string(JSON.stringify({"checks":checks,"failures":failures,"observed_default":observed},"\t"))
	print("GIANT P1 ",checks.size()," checks / ",failures.size()," failures; default ",JSON.stringify(observed))
	quit(0 if failures.is_empty() else 1)

func _boundaries() -> void:
	session.reset()
	session.set_controlled(0)
	session._begin_charge()
	check("visible lock prioritizes possessed player not guide or centroid", session.monster.target_identity == session.controlled)
	var locked: Vector3 = session.monster.direction
	session.players[0].position += Vector3.RIGHT * 10
	session._step_monster()
	check("moving lure cannot steer committed windup", session.monster.direction == locked)
	fixture()
	var armor: int = session.armor_hp
	for i in range(30): session.apply_hunter_damage(session.players[0],143,"BODY")
	check("body damage never drains mud armor", session.armor_hp == armor and not session.armor_broken)
	session.controlled = 0
	session.monster.phase = "wall_stagger"
	check("stagger head window restores normal source damage", session.apply_hunter_damage(session.players[0],143,"HEAD") == 143 and session.armor_hp == armor-143)
	fixture()
	var p: Dictionary = session.players[2]
	p.position = Vector3(0,0,10)
	session._resolve_obstacle(p,Vector3(0,0,-10))
	check("fast hunter cannot tunnel across real rock", is_equal_approx(p.position.z,-1.75))
	p.position = Vector3(0,5,10)
	session._resolve_obstacle(p,Vector3(0,5,-10))
	check("airborne hunter above rock not ground-pushed",p.position == Vector3(0,5,10))
	p.position = Vector3.ZERO
	session._resolve_obstacle(p,p.position)
	check("owned malformed overlap resolves without losing height",p.position.length() >= 1.75)
	check("rock blocks low strikes but not high beams", session.obstacle_blocks(Vector3(0,1,-4),Vector3(0,1,4)) and not session.obstacle_blocks(Vector3(0,4,-4),Vector3(0,4,4)))
	session.armor_broken = true
	session.monster.remaining = 1
	session.rush_step(Vector3(0,0,-20),Vector3(0,0,20))
	for i in range(150): session._step_monster()
	check("wall collision cancels strengthened second leg",session.charge_leg != 2 and session.wall_contacts == 1)
	fixture()
	session.obstacle_position = Vector3(-30,0,-30)
	session.monster.position = Vector3(39,0,0)
	session.monster.direction = Vector3.RIGHT
	session.monster.remaining = 30
	session._step_monster()
	check("arena clamp is recovery not rock stagger",session.monster.phase == "recover" and session.wall_contacts == 0)
	session.reset()
	session.set_controlled(-1)
	session.obstacle_position = Vector3(40,0,40)
	session.monster.position = Vector3.ZERO
	session.monster.direction = Vector3.BACK
	session.players[0].position = Vector3(0,0,1)
	session._begin_charge()
	session.sweep_charge(Vector3(0,0,-4),Vector3(0,0,4))
	var hit_count: int = session.players[0].hits
	session.players[0].mode = "ground"
	session.players[0].protection = 0
	session.sweep_charge(Vector3(0,0,4),Vector3(0,0,-4))
	check("same-generation target cannot be hit in both return legs",session.players[0].hits == hit_count)
	for kind in ["laser","stink","slam","tusk"]:
		_contact_setup(kind)
		session.special.age = 0
		for i in range(10): session._step_special()
		check(kind+" windup has no incoming damage/history",session.special._history.is_empty() and session.players[0].hp == 180 and not session._pending_contact)
		_contact_setup(kind)
		for player in session.players: player.mode = "air"
		session._step_special()
		check(kind+" airborne targets excluded without consuming history",session.special._history.is_empty() and not session._pending_contact)
		_contact_setup(kind)
		session.monster.hp = 0
		session.tick()
		check(kind+" death cancels active hazard and projectile",session.status == "victory" and session.special.contacts([]).is_empty() and (session.special.cancelled or session.special.kind.is_empty()))
	session.reset()
	session._begin_special()
	for i in range(60): session._step_special()
	var head: Dictionary = session.head_volume()
	var body: Dictionary = session.hurt_volumes()[1]
	check("airborne source head and body share entity lift, no ghost ground hurtbox",head.a.y > 5 and body.a.y > 5 and not AttackEvents.volumes_intersect(body,{"kind":"sphere","a":Vector3.ZERO,"radius":.5}))
	session.special.origin = Vector3(39,0,39)
	session.special.age = 31
	for i in range(70): session.special.tick(Vector3(4500,0,4500))
	check("giant aerial tracking bounds arena and total budget",session.special.origin.x <= 39 and session.special.origin.z <= 39 and session.special._travel <= 4.001)
	session.reset()
	check("full reset clears break effects cooldown and histories",session.break_effect.is_empty() and session.next_special_tick == 240 and session.special_index == 0 and session.specials_seen.is_empty() and session.charge_hits.is_empty())

func _specials() -> void:
	var special := SandboxSpecial.new()
	check("original default profile unchanged", special.arena_half == 10 and special.slam.height == 5 and special.moves.laser.damage == 20 and special.moves.stink.damage == 12)
	session.reset()
	session.monster.phase = "recover"
	session._step_boss_pose(false)
	session.special_index = 2
	session._begin_special()
	check("special muzzle samples selected special pose, not stale recovery clip",session.boss_clip == 1001 and session.special.mouth().distance_to(session.head_transform().origin) < .001)
	for kind in ["laser","stink","slam","tusk"]:
		special.begin(kind,Vector3.ZERO,0)
		var contacts := 0
		for i in range(250):
			special.tick()
			var shape := special._projectile_sweep() if kind == "tusk" and special.projectile.get("active",false) else special.volume()
			if not shape.is_empty():
				var targets: Array[Dictionary] = []
				for identity in range(16):
					targets.append({"identity":identity,"generation":1,"eligible":true,"volumes":[{"kind":"sphere","a":shape.a,"radius":.4}]})
				contacts += special.contacts(targets).size()
		check(kind+" once per identity across entire active window",contacts == (1 if kind == "tusk" else 16))
		check(kind+" bounded cleanup",special.kind.is_empty() and special.projectile.is_empty() and special._history.is_empty())
	fixture()
	session.set_controlled(0)
	session._begin_special()
	for i in range(60): session._step_special()
	var height: float = session.monster.position.y
	check("giant real entity ascent not render-only", height > 5 and height < 12)
	session.cancel_charge()
	for i in range(30): session._step_special()
	check("cancel ascent bounded no damage descent to ground", session.monster.position.y == 0 and session.special.kind.is_empty())
	session.reset()
	var giant_projectile := session.special
	giant_projectile.mouth_offset = session.head_local.origin
	giant_projectile.aim_point = Vector3(25,1,24)
	giant_projectile.begin("tusk",Vector3(2500,0,0),0)
	var travelled := 0.0
	var outside_old_arena := false
	var above_floor := true
	for i in range(100):
		giant_projectile.tick()
		if giant_projectile.projectile.get("active",false):
			travelled = maxf(travelled,giant_projectile.projectile.distance)
			outside_old_arena = outside_old_arena or giant_projectile.projectile.position.x > 10
			above_floor = above_floor and giant_projectile.projectile.position.y >= giant_projectile.moves.tusk.radius-.0001
	check("giant projectile outside10m uses arena40 bounded range24 lifetime",outside_old_arena and travelled > 8 and travelled <= 24 and giant_projectile.kind.is_empty() and giant_projectile.projectile.is_empty())
	check("giant aimed tooth cannot fly under floor",above_floor)
	giant_projectile.laser_offset = Vector3(0,4,1)
	giant_projectile.mouth_offset = giant_projectile.laser_offset
	giant_projectile.aim_point = Vector3(0,1,10)
	giant_projectile.begin("laser",Vector3.ZERO,0)
	var beam: Dictionary = giant_projectile.volume()
	check("giant downward laser stops at floor without underground geometry",beam.b.y >= giant_projectile.moves.laser.radius-.0001 and beam.a.distance_to(beam.b) < giant_projectile.laser_length)
	session.reset()
	check("restart clears armor specials histories pending and HP owner",session.armor_hp == 600 and not session.armor_broken and session.special.kind.is_empty() and session.special.projectile.is_empty() and session._pending_launch.is_empty() and session.local_controller.state.hp == session.players[0].hp)

func _contact_setup(kind: String, guarded: bool = false) -> void:
	session.reset()
	session.controlled = 0
	session.monster.position = Vector3.ZERO
	session.monster.direction = Vector3.BACK
	session.monster.phase = "special"
	session.monster.target_identity = 0
	session.monster.target_generation = session.players[0].generation
	session.special.mouth_offset = Vector3(0,1.05,1.35)
	session.special.laser_offset = Vector3(0,1.05,0.8)
	session.special.aim_point = null
	session.special.begin(kind,Vector3.ZERO,0)
	var location := Vector3.ZERO
	if kind == "laser": location = Vector3(0,0,1.35)
	if kind == "stink": location = Vector3(0,0,-3.5)
	if kind == "tusk": location = Vector3(0,0,1.35)
	for p in session.players:
		p.position = location
		p.yaw = atan2(location.x,location.z) + (PI if guarded and location.length_squared() > 0 else 0.0)
	session._bind_controller()
	if guarded:
		session.local_controller.tick(HunterController.TRIANGLE,0,session.local_controller.state.yaw)
		for i in range(100): session.local_controller.tick(0,0,session.local_controller.state.yaw)
		for i in range(3): session.local_controller.tick(HunterController.R,0,session.local_controller.state.yaw)
	var move: Dictionary = session.special.moves[kind]
	session.special.age = int(move.windup)-1
	if kind == "slam":
		var slam: Dictionary = session.special.slam
		session.special.age = int(slam.windup+slam.ascent+slam.hover+slam.lock+slam.descent)-1

func _multiplayer_specials() -> void:
	for kind in ["laser","stink","slam","tusk"]:
		_contact_setup(kind)
		session._step_special()
		var first := session.events.filter(func(event): return event.event == "special_contact")
		check(kind+" giant actual incoming submits distinct multiplayer identities",first.size() == (1 if kind == "tusk" else 16))
		check(kind+" local HP not fake-written before source consumes incoming",session.players[0].hp == 180 and session.local_controller.state.hp == 180)
		session._step_local(session.players[0],{})
		check(kind+" source consumes exact original damage once",session.players[0].hp == 180-int(session.special.moves[kind].damage) and session.players[0].hp == session.local_controller.state.hp)
		for i in range(4): session._step_special()
		check(kind+" active history bounded by16 identities",session.special._history.size() <= 16)
		_contact_setup(kind,true)
		session._step_special()
		var guarded_contacts := session.events.filter(func(event): return event.event == "special_contact" and event.identity == 0)
		check(kind+" actual source guard queues without launch",guarded_contacts.size() == 1 and guarded_contacts[0].status == "guarded" and session._pending_launch.is_empty())
		session._step_local(session.players[0],{"held":HunterController.R})
		var move: Dictionary = session.special.moves[kind]
		var chip := 0 if move.impact < 15 else int(move.damage/4)
		check(kind+" original source guard chip not multiplied4",session.players[0].hp == 180-chip and session.local_controller.state.hp == session.players[0].hp)
		_contact_setup(kind)
		var old_epoch: int = session.players[0].generation
		session._step_special()
		session.respawn(0)
		check(kind+" respawn invalidates queued local incoming and launch",session.players[0].generation > old_epoch and session._pending_launch.is_empty() and not session._pending_contact and session.local_controller.state.hp == 180)
		var s := SandboxSpecial.new()
		s.begin(kind,Vector3.ZERO,0)
		s.stage = "active"
		if kind == "tusk": s.projectile = {"active":true,"position":s.mouth(),"previous":s.mouth(),"expired":false}
		var shape: Dictionary = s._projectile_sweep() if kind == "tusk" else s.volume()
		check(kind+" ineligible evade does not consume active history",s.contacts([{"identity":0,"generation":1,"eligible":false,"volumes":[{"kind":"sphere","a":shape.a,"radius":.4}]}]).is_empty() and s._history.is_empty())
		var target: Dictionary = {"identity":0,"generation":1,"eligible":true,"volumes":[{"kind":"sphere","a":shape.a,"radius":.4},{"kind":"sphere","a":shape.a,"radius":.4}]}
		check(kind+" overlapping hurt regions do not double damage",s.contacts([target]).size() == 1 and s.contacts([target]).is_empty())
		target.generation = 2
		check(kind+" current generation replaces history; spent tusk remains spent",s.contacts([target]).size() == (0 if kind == "tusk" else 1) and s._history.size() == 1)

func _default_run() -> void:
	session.configure(source.data.combat,16,1045,source.data,1.15)
	var first_wall := -1
	var first_break := -1
	var saw_brake := false
	var saw_second := false
	var head_contacts := 0
	var max_y := 0.0
	for i in range(2600):
		session.tick()
		for event in session.events:
			if event.event == "wall_collision" and first_wall < 0: first_wall = session.tick_id
			if event.event == "head_broken" and first_break < 0: first_break = session.tick_id
			if event.event == "hunter_hit" and event.target_region == "HEAD": head_contacts += 1
		saw_brake = saw_brake or session.monster.phase == "brake"
		saw_second = saw_second or session.monster.phase == "second_charge"
		max_y = maxf(max_y,session.monster.position.y)
		if session.specials_seen.size() == 4 and saw_second and first_break > 0: break
	observed = {"ticks":session.tick_id,"first_wall":first_wall,"first_break":first_break,"brakes":saw_brake,"second_leg":saw_second,"head_contacts":head_contacts,"specials":session.specials_seen.duplicate(),"max_monster_y":max_y,"player_hp":session.players[0].hp,"boss_hp":session.monster.hp,"breaks":session.breaks,"armor_hp":session.armor_hp}
	check("default actual guide naturally hits pillar early", first_wall > 0 and first_wall < 90)
	check("default real bot region strikes break armor not instant", first_break > first_wall+60 and first_break < 1200 and session.breaks == 1)
	check("default strengthened two leg chain observed",saw_brake and saw_second)
	check("default exclusive scheduler automatically sees all four",session.specials_seen.size() == 4 and max_y == 12)
