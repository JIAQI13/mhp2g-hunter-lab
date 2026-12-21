extends SceneTree

const Session = preload("res://scripts/giant_hunt_session.gd")
var checks: Array[String] = []
var failures: Array[String] = []
var session := Session.new()
var source := HunterAnimator.new()
var metrics: Dictionary = {}

func check(label: String, ok: bool) -> void:
	checks.append(label)
	if not ok:
		failures.append(label)
		print("ASSERT FAIL: ", label)

func _initialize() -> void:
	check("real shared animation source", source.load_data())
	check("real combat power46", session.configure(source.data.combat) and session.damage == 46)
	check("default real player controller0", session.controlled == 0 and session.local_controller is HunterController)
	check("explicit bot-only fixtures relinquish possession", session.set_controlled(-1))
	_run()
	_benchmark(16)
	_benchmark(120)
	var file := FileAccess.open(preload("res://tests/result_output.gd").path("res://tests/giant_session_results.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"checks": checks, "failures": failures, "metrics": metrics, "note": "120 is logic-only; no 120 renderer or networking", "engine": Engine.get_version_info().string}, "\t"))
	print("GIANT SESSION ", checks.size(), " checks / ", failures.size(), " failures; ", JSON.stringify(metrics))
	quit(0 if failures.is_empty() else 1)

func fixture() -> void:
	session.reset()
	session.monster.position = Vector3(0, 0, -20)
	session.monster.direction = Vector3(0, 0, 1)
	for i in range(16):
		session.players[i].position = Vector3((i % 4 - 1.5) * 1.8, 0, (i / 4) * 2)

func _run() -> void:
	var clone := HunterAnimator.new()
	clone.use_shared_data(source.data)
	clone.set_animation(1004, 0, 0)
	clone.tick(2)
	check("immutable source identity shared, clocks independent", is_same(clone.data, source.data) and source.tracks[0].currentframe != clone.tracks[0].currentframe)
	fixture()
	session.sweep_charge(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check("high speed sweep all16 simultaneous", session.charge_hits.size() == 16 and session.events[-1].count == 16)
	var hp: int = session.players[0].hp
	session.sweep_charge(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check("each identity generation hit once per charge", session.players[0].hp == hp and session.charge_hits.size() == 16)
	var start: Vector3 = session.players[0].position
	var highest := 0.0
	var landed := false
	for i in range(65):
		session.tick({0: {"move": Vector3.RIGHT, "attack": true, "dodge": true}})
		highest = maxf(highest, session.players[0].position.y)
		check("trajectory finite floor bounds tick%d" % i, session.players[0].position.is_finite() and session.players[0].position.y >= 0 and absf(session.players[0].position.x) <= Session.LIMIT)
		landed = landed or session.players[0].landings == 1
	check("ballistic arc translates and rises >3m", highest > 3 and session.players[0].position.distance_to(start) > 3)
	check("single landing and recovery return ground", landed and session.players[0].landings == 1 and session.players[0].mode == "ground")
	check("air inputs do not attack", session.players[0].attacks == 0)
	fixture()
	session.players[0].position.x = 10
	session.sweep_charge(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check("parallel far player not hit", session.players[0].hp == 180)
	check("all other distinct identities retain launch state", session.charge_hits.size() == 15 and session.players[1].mode == "air" and session.players[15].mode == "air")
	var history_size := session.charge_hits.size()
	session.players[1].mode = "ground"
	session.sweep_charge(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check("dedup after artificial ground reentry", session.players[1].hits == 1)
	var monster_epoch: int = session.monster.generation
	session.respawn(1)
	check("hunter respawn cannot change monster target identity", session.monster.generation == monster_epoch)
	session.players[1].position = Vector3.ZERO
	session.players[1].protection = 0
	session.sweep_charge(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check("respawn generation eligible independently", session.players[1].hits == 2 and session.charge_hits.size() == history_size)
	for i in range(100):
		session.respawn(1)
		session.players[1].position = Vector3.ZERO
		session.players[1].protection = 0
		session.sweep_charge(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check("100 respawn generations never grow history", session.charge_hits.size() == history_size)
	session.cancel_charge()
	check("cancel clears owned attack history", session.charge_hits.is_empty() and session.monster.phase == "recover")
	var old_attack := session.attack_id
	var old_generation: int = session.players[1].generation
	session.reset()
	check("reset advances beyond every respawn epoch and attack identity", session.generation > old_generation and session.players[1].generation > old_generation and session.attack_id > old_attack and session.charge_hits.is_empty())
	var reset_position: Vector3 = session.players[1].position
	session.tick({1: {"generation": old_generation, "move": Vector3.RIGHT, "attack": true}})
	check("pre-reset respawn input cannot control new identity epoch", session.players[1].position.x < reset_position.x + 0.1 and session.players[1].action != "attack")
	fixture()
	session.players[0].mode = "air"
	session.players[0].velocity = Vector3(200, 12, 200)
	session.players[0].position = Vector3(44, 1, 44)
	var before: Vector3 = session.players[0].position
	session.sweep_charge(Vector3(0, 0, -20), Vector3(0, 0, 50))
	check("air immune to sweep", session.players[0].hp == 180)
	session.tick()
	check("air wall clamp cancels outward velocity", session.players[0].position.x <= Session.LIMIT - Session.HUNTER_RADIUS and session.players[0].velocity.x == 0)
	check("air not touched by ground separation", session.players[0].position.y > before.y)
	fixture()
	session.players[0].protection = 10
	session.sweep_charge(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check("explicit landing protection gate", session.players[0].hp == 180)
	session.reset()
	var batch_peak := 0
	for i in range(200):
		session.tick()
		for e in session.events:
			if e.event == "charge_batch": batch_peak = maxi(batch_peak, e.count)
	check("default guide pillar cancels first rush and opens real head damage", session.wall_contacts == 1 and session.armor_hp < Session.ARMOR_HP and session.monster.hp < session.monster.max_hp)
	metrics.default_charge = {"max_hits": session.max_charge_hits, "peak_air": session.peak_air, "max_same_tick": batch_peak}
	check("single monster and sixteen player step owners", session.monster_steps == session.tick_id and session.player_steps == session.tick_id * 16)
	var bounded := true
	var max_history := 0
	var outcome_tick := 0
	for i in range(10000):
		session.tick()
		if session.status != "hunting" and outcome_tick == 0: outcome_tick = session.tick_id
		max_history = maxi(max_history, session.charge_hits.size())
		bounded = bounded and session.events.size() <= 33 and session.charge_hits.size() <= 16
		for p in session.players:
			bounded = bounded and p.position.is_finite() and p.position.y >= 0 and absf(p.position.x) <= Session.LIMIT and absf(p.position.z) <= Session.LIMIT
	check("long hunt finite bounded events history positions", bounded)
	check("default hunt finite victory or defeat", session.status != "hunting")
	metrics.default_outcome = {"status": session.status, "ticks_to_outcome": outcome_tick, "ticks_examined": session.tick_id, "boar_hp": session.monster.hp, "max_history": max_history}
	session.reset()
	session.monster.hp = 0
	session.tick()
	check("victory cancels attack owner", session.status == "victory" and session.charge_hits.is_empty())
	session.reset()
	for p in session.players: p.hp = 0
	session.tick()
	check("defeat cancels attack owner", session.status == "defeat")
	session.reset()
	session.paused = true
	session.tick()
	check("pause does not tick", session.tick_id == 0)
	fixture()
	session.players[0].position = Vector3(0, 0, -22)
	session.sweep_charge(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check("rear hit still has horizontal impulse", Vector2(session.players[0].velocity.x, session.players[0].velocity.z).length() > 10)
	session.cancel_charge()
	for p in session.players: p.hp = 0
	session.tick()
	for i in range(70): session.tick()
	check("terminal defeat settles every owned trajectory", session.players.all(func(p): return p.mode == "dead" and p.position.y == 0 and p.velocity == Vector3.ZERO))
	fixture()
	session.players[0].position = Vector3(0, 0, -25)
	session.sweep_charge(Vector3(0, 0, -20), Vector3(0, 0, -20))
	check("outside capsule rear is not false hit", session.players[0].hp == 180)
	fixture()
	var before_input: Vector3 = session.players[0].position
	session.tick({0: {"generation": -1, "move": Vector3.RIGHT, "attack": true}})
	check("stale generation input discarded", session.players[0].position.x < before_input.x + 0.1 and session.players[0].action != "attack")

func _benchmark(count: int) -> void:
	session.reset(count)
	session.monster.hp = 100000000
	for p in session.players: p.hp = 100000000
	for i in range(300): session.tick()
	var memory_start := Performance.get_monitor(Performance.MEMORY_STATIC)
	var times: Array[int] = []
	var sum_time := 0
	var start := Time.get_ticks_usec()
	for i in range(3000):
		var t := Time.get_ticks_usec()
		session.tick()
		var elapsed := Time.get_ticks_usec() - t
		times.append(elapsed)
		sum_time += elapsed
	var wall := Time.get_ticks_usec() - start
	var memory_end := Performance.get_monitor(Performance.MEMORY_STATIC)
	times.sort()
	metrics[str(count)] = {"warmup": 300, "ticks": 3000, "mean_us": sum_time / 3000.0, "p95_us": times[2849], "elapsed_s": wall / 1000000.0, "static_growth_bytes": memory_end - memory_start, "static_bytes": memory_end}
	check("bounded warm memory%d" % count, memory_end - memory_start < 1000000)
