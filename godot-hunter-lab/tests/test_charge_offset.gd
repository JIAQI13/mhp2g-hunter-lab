extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const UPSWING = HunterController.TRIANGLE | HunterController.CIRCLE
const SPAWN = Vector3(0, 0, -250)

class CountingAnimator extends HunterAnimator:
	var calls := 0
	func tick(step: float) -> Dictionary:
		calls += 1
		return super.tick(step)

class CountingHunter extends HunterController:
	var grants := 0
	func grant_offset() -> void:
		grants += 1
		super.grant_offset()

var pa := CountingAnimator.new()
var ma := CountingAnimator.new()
var player := CountingHunter.new()
var monster := BulldromeController.new()
var session := HuntSession.new()
var checks: Array = []
var failures: Array = []
var cases: Dictionary = {}
var history: Dictionary
var ticks := 0

func check(label: String, condition: bool) -> void:
	if condition:
		checks.append(label)
	else:
		failures.append(label)

func _initialize() -> void:
	check("assets", pa.load_data() and ma.load_data("res://assets/bulldrome_data.json"))
	player.configure(pa)
	player.tick(0, 0, 0)
	var pl: float = -minf(pa.world_pose[5].origin.y, pa.world_pose[8].origin.y) * 0.01 + 0.055
	check("boar", monster.configure(ma))
	monster.sandbox_specials_enabled = true
	session.monster_spawn = SPAWN
	check("session", session.configure(player, monster, pa, ma, pl, -float(ma.data.mesh.standing_min_y) * 0.01))
	if failures.is_empty():
		check("default off", session.get("offset_enabled") == false)
		_natural()
		_charge()
		_window()
		_exclusions()
	var written := Results.write("charge_offset_results.json", {"checks":checks, "failures":failures, "cases":cases, "ticks":ticks})
	print("CHARGE OFFSET ", checks.size(), " passed / ", failures)
	quit(0 if written and failures.is_empty() else 1)

func _start(label: String, spawn := SPAWN, enabled := true) -> void:
	session.set("offset_enabled", enabled)
	session.monster_spawn = spawn
	session.reset()
	player.grants = 0
	pa.tick(0)
	ma.tick(0)
	history = {}
	cases[label] = history

func _step(held := 0, forward := false) -> void:
	var pc := pa.calls
	var mc := ma.calls
	var r := session.tick({"held":held, "mag":127 if forward else 0, "bits":0x100000 if forward else 0,
		"direction":32768 + roundi(1.15 * 65536.0 / TAU) if forward else player.state.yaw})
	ticks += 1
	if not r.has("ticks") or not r.has("player") or not r.has("monster"):
		failures.append("incomplete session tick %d" % ticks)
		return
	if pa.calls != pc + 1 or ma.calls != mc + 1 or r.ticks != session.ticks or not r.player.ready or not r.monster.ready:
		failures.append("unpaired tick %d" % ticks)
	for e in r.events:
		if not history.has(e.event):
			history[e.event] = []
		history[e.event].append(r.ticks)
		if e.event == "offset":
			history.position = e.position
			check("immediate retirement @%d" % r.ticks, session.monster_attack_events.snapshot().attacks.is_empty())
	if player.grants != _at("offset").size():
		failures.append("grant count differs from offset count @%d" % ticks)

func _at(event: String) -> Array:
	return history.get(event, [])

# Rebuild attack geometry from the exported tables, not from an offset/contact result.
func _point(anim: HunterAnimator, actor: Dictionary, lift: float, bone: int, point: Array) -> Vector3:
	var local: Vector3 = anim.world_pose[bone] * Vector3(point[0], point[1], point[2])
	return AttackEvents.world_point(local, actor, lift)

func _volume(anim: HunterAnimator, actor: Dictionary, lift: float, shape: Dictionary) -> Dictionary:
	var a := _point(anim, actor, lift, shape.bone, shape.point_a)
	var b := _point(anim, actor, lift, shape.bone, shape.point_b) if shape.kind == 1 else a
	return {"kind":"capsule" if shape.kind == 1 else "sphere", "a":a, "b":b, "radius":shape.radius * 0.01}

func _inside(v: Dictionary, p: Vector3) -> bool:
	var nearest: Vector3 = v.a if v.kind == "sphere" else Geometry3D.get_closest_point_to_segment(p, v.a, v.b)
	return nearest.distance_to(p) <= v.radius + 0.00001

func _overlap(record: int, verify_position := false) -> bool:
	var boar: Dictionary
	if record == 0:
		boar = monster.sandbox_special.volume()
	else:
		var combat: Dictionary = ma.data.combat
		var key := str(int(combat.records[str(record)].shape_selector))
		boar = _volume(ma, monster.state, session.monster_lift, combat.shapes[key][0])
	for shape in pa.data.combat.shapes["0"]:
		var blade := _volume(pa, player.state, session.player_lift, shape)
		if AttackEvents.volumes_intersect(blade, boar):
			if not verify_position or (history.get("position") is Vector3 and _inside(boar, history.position) and _inside(blade, history.position)):
				return true
	return false

func _active(owner: AttackEvents, record: int) -> bool:
	return owner.snapshot().attacks.any(func(a): return a.record == record and a.state == 2)

func _natural() -> void:
	# Main spawns, orbit 1.15, real AI throughout. First charge interrupts the draw follow-up.
	_start("natural_turn")
	monster.ai_enabled = true
	for t in range(1, 153):
		_step(HunterController.TRIANGLE if t <= 3 else UPSWING if t in [29, 108] else 0, t >= 88 and t <= 91)
	check("turn S0 touches blade but is not active", _overlap(2) and not _active(session.monster_attack_events, 2) and _at("offset").is_empty())
	check("first incoming submitted once, damage before turn still counts", _at("player_damage") == [41] and _at("monster_damage") == [152])
	_step()
	check("natural record 1 vs turn sphere, independent of hurt history", _active(session.hunter_attack_events, 1) and _overlap(2) and _at("offset") == [153])
	check("turn contact in world metres", _overlap(2, true))
	_step()
	check("next sample enters hit", monster.state.mode == "hit" and _at("monster_reaction") == [154])
	for i in range(16):
		_step()
	check("no replay, no extra damage", _at("offset") == [153] and session.monster_hits == 1 and session.hunter_hits == 1)

	_start("natural_both_hurt_only")
	for t in range(1, 168):
		_step(HunterController.TRIANGLE if t <= 3 else UPSWING if t in [29, 121] else 0)
	check("two simultaneous hurt contacts do not imply attack intersection", _active(session.hunter_attack_events, 1) and _active(session.monster_attack_events, 2) and not _overlap(2) and _at("monster_damage") == [167] and _at("incoming_contact") == [40, 167] and _at("offset").is_empty())
	_step()
	check("miss preserves incoming", _at("player_damage") == [41, 168] and player.state.hp == 60)

# Stagger AI start relative to a real J draw and J+K attack. No spawned records, pose edits or enlarged shapes.
func _prepare(ai_tick: int, sweep := false) -> void:
	for t in range(1, 76):
		monster.ai_enabled = t >= ai_tick
		var held := HunterController.TRIANGLE if t <= 3 else 0
		if sweep and t >= 45 and t <= 47:
			held = HunterController.CIRCLE
		elif not sweep and t == 33:
			held = UPSWING
		_step(held)

func _charge() -> void:
	_start("classic", SPAWN, false)
	_prepare(37)
	_step()
	check("classic clash geometry trades", _active(session.monster_attack_events, 4) and _overlap(4) and _at("offset").is_empty() and _at("incoming_contact") == [76] and _at("monster_damage") == [76])
	_step()
	check("classic queue submitted", player.state.hp == 80 and monster.state.hp == 954 and _at("player_damage") == [77])

	_start("charge")
	_prepare(37)
	check("both delayed through 75", not _active(session.hunter_attack_events, 1) and not _active(session.monster_attack_events, 4) and _at("offset").is_empty())
	_step()
	check("first active step offsets before queue", _at("offset") == [76] and _overlap(4, true) and _at("incoming_contact").is_empty() and session.monster_hits == 0)
	check("session grants once on clash", player.grants == 1)
	check("outgoing settled once", _at("monster_damage") == [76] and monster.state.hp == 954 and session.total_monster_damage == 46)
	for i in range(10):
		_step()
	check("hit replaces charge without latent incoming", _at("monster_reaction") == [77] and _at("offset") == [76] and player.state.hp == 100 and session.hunter_hits == 1)

	_start("weapons_only", Vector3(0, 0, -320))
	_prepare(37)
	_step()
	check("attack vs attack without either hurt contact", _overlap(4) and _at("offset") == [76] and session.hunter_hits == 0 and session.monster_hits == 0)
	_step()
	check("hit without synthetic damage", monster.state.mode == "hit" and player.state.hp == 100)
	check("blade still hits body on next step", _at("monster_damage") == [77] and session.total_monster_damage == 46 and player.grants == 1)

	_start("lethal")
	monster.state.hp = 1
	_prepare(37)
	_step()
	check("same-sample kill beats offset and queue", _overlap(4) and session.round_state == "victory" and session.total_monster_damage == 1 and _at("offset").is_empty() and _at("incoming_contact").is_empty())
	_step()
	check("death reaction not replaced", monster.state.mode == "dying" and session.monster_attack_events.snapshot().attacks.is_empty())

func _window() -> void:
	_start("sixth", Vector3(-90, 0, -250))
	_prepare(42)
	for i in range(5):
		_step()
	check("overlap during monster delay rejected", _overlap(4) and _active(session.hunter_attack_events, 1) and not _active(session.monster_attack_events, 4) and _at("offset").is_empty())
	_step()
	check("sixth step included, even after body hit", _at("offset") == [81] and _overlap(4, true) and _at("monster_damage") == [78])

	_start("seventh", Vector3(-100, 0, -200))
	_prepare(43)
	for i in range(7):
		_step()
	check("seventh step excluded despite real overlap", _active(session.hunter_attack_events, 1) and _active(session.monster_attack_events, 4) and _overlap(4) and _at("offset").is_empty() and _at("incoming_contact") == [82])
	_step()
	check("late contact submitted", player.state.hp == 80)

func _exclusions() -> void:
	_start("windup")
	_prepare(36)
	check("blade still delayed when charge hits", _overlap(4) and not _active(session.hunter_attack_events, 1) and _at("incoming_contact") == [75] and _at("offset").is_empty())
	_step()
	check("prior pending interrupts swing", _at("player_damage") == [76] and _at("offset").is_empty())

	_start("sweep", Vector3(0, 0, -360))
	_prepare(37, true)
	_step()
	check("K sweep uses same shapes but not record 1", _active(session.hunter_attack_events, 2) and _active(session.monster_attack_events, 4) and _overlap(4) and _at("offset").is_empty())

	for move in ["laser", "stink"]:
		_start(move)
		var begin: int = 77 - monster.sandbox_special.MOVES[move].windup
		for t in range(1, 77):
			monster.ai_enabled = t >= begin
			if t == begin:
				check(move + " fixture begin", monster.begin_special(move, player.state.position))
			_step(HunterController.TRIANGLE if t <= 3 else UPSWING if t == 33 else 0)
		check(move + " active special intersects but queues normally", _active(session.hunter_attack_events, 1) and _overlap(0) and _at("offset").is_empty() and _at("incoming_contact") == [76])
		_step()
		check(move + " special submitted", _at("player_damage") == [77])
