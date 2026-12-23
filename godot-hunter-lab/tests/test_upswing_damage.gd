extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const RELEASE = {"upswing_power":1.5, "upswing_tier":2, "upswing_stagger":2.0, "upswing_delay":0}

# Use the real draw, J+K animation and boar charge. Only the producer's new fields are a fixture.
class ReleaseHunter extends HunterController:
	var release: Dictionary = {}
	func tick(held: int, magnitude: int, direction: int, directional_bits: int = 0) -> Dictionary:
		var result := super.tick(held, magnitude, direction, directional_bits)
		for event in result.events:
			if event.event == "attack_spawn" and event.record == 1:
				event.merge(release, true)
		return result

var pa := HunterAnimator.new()
var ma := HunterAnimator.new()
var player := ReleaseHunter.new()
var monster := BulldromeController.new()
var session := HuntSession.new()
var combat := HunterCombat.new()
var failures: Array = []
var checks: Array = []
var hunts: Dictionary = {}

func check(label: String, ok: bool) -> void:
	if ok:
		checks.append(label)
	else:
		failures.append(label)
		print("ASSERT FAIL: ", label)

func _initialize() -> void:
	check("assets", pa.load_data() and ma.load_data("res://assets/bulldrome_data.json"))
	player.configure(pa)
	player.tick(0, 0, 0)
	var pl: float = -minf(pa.world_pose[5].origin.y, pa.world_pose[8].origin.y) * 0.01 + 0.055
	check("controllers", monster.configure(ma) and combat.configure(pa.data.combat))
	session.monster_spawn = Vector3(0, 0, -250)
	check("session", session.configure(player, monster, pa, ma, pl, -float(ma.data.mesh.standing_min_y) * 0.01))
	if failures.is_empty():
		_clock()
		_invalid()
		_training()
		_hunts()
	var written := Results.write("upswing_damage_results.json", {"checks":checks, "failures":failures, "hunts":hunts})
	print("UPSWING DAMAGE ", checks.size(), " passed / ", failures.size(), " failed")
	quit(0 if written and failures.is_empty() else 1)

func _actor(fields: Dictionary, record := 1, scale := 100) -> Dictionary:
	var event := {"event":"attack_spawn", "primary":1407, "record":record, "attack_id":1,
		"attack_scale":scale, "blend_count":0, "start":0}
	event.merge(fields, true)
	return {"primary":1407, "yaw":0, "position":Vector3.ZERO, "events":[event]}

func _matches(row: Dictionary, fields: Dictionary) -> bool:
	for key in ["upswing_power", "upswing_tier", "upswing_stagger"]:
		if row.has(key) != fields.has(key) or row.get(key) != fields.get(key):
			return false
	return not row.has("upswing_delay")

func _clock() -> void:
	var owner := combat.attack_events
	# A small fixture at the actual tip capsule, independent of the current animation phase.
	var point := AttackEvents.world_point(pa.world_pose[14] * Vector3(0, 0, 220), _actor({}), 0)
	var targets: Array[Dictionary] = [{"identity":"tip", "generation":1, "eligible":true,
		"volumes":[{"kind":"sphere", "a":point, "radius":0.05}]}]
	for delay in [-1, 0, 1, 60]:
		owner.reset()
		var fields := {} if delay < 0 else RELEASE.merged({"upswing_delay":delay}, true)
		var state := _actor(fields)
		var first: int = 40 if delay < 0 else delay + 1
		var contacts: Array = []
		var active: Array = []
		var offset_steps: Array = []
		for t in range(first + 16):
			# Replay the notification every tick, including retirement.
			var hits := owner.tick(state, pa, 0, targets)
			var attacks: Array = owner.snapshot().attacks
			if t == 0:
				check("S0 delay=%d" % delay, attacks.size() == 1 and attacks[0].state == 1 and attacks[0].delay == first - 1 and _matches(attacks[0], fields))
			if not attacks.is_empty() and attacks[0].state == 2:
				active.append(t)
			if not owner.active_volumes(state, pa, 0, [1], 6).is_empty():
				offset_steps.append(t)
			for hit in hits:
				contacts.append(t)
				check("contact delay=%d" % delay, _matches(hit, fields) and hit.attack_scale == 100 and hit.delay_byte == 80)
		check("first and only contact delay=%d" % delay, contacts == [first])
		check("14 active steps delay=%d" % delay, active == range(first, first + 14))
		check("6 offset steps delay=%d" % delay, offset_steps == range(first, first + 6))

func _invalid() -> void:
	var owner := combat.attack_events
	var rejected := true
	for key in RELEASE:
		var partial := RELEASE.duplicate()
		partial.erase(key)
		owner.reset()
		owner.advance(_actor(partial), pa, 0)
		rejected = rejected and owner.snapshot().last_attack_id == 0
	check("partial releases rejected without consuming ID", rejected)
	var bad := {"upswing_power":[NAN, INF, 0.99, 6.01, "2"], "upswing_stagger":[NAN, -INF, 0.0, 6.01, false],
		"upswing_tier":[-1, 4, 1.5, true], "upswing_delay":[-1, 61, 0.5, "0"], "attack_scale":[-1, 256, 1.5]}
	for key in bad:
		rejected = true
		for value in bad[key]:
			owner.reset()
			var state := _actor(RELEASE)
			state.events[0][key] = value
			owner.advance(state, pa, 0)
			rejected = rejected and owner.snapshot().last_attack_id == 0 and owner.snapshot().attacks.is_empty()
		check("invalid " + key, rejected)
	owner.reset()
	owner.advance(_actor(RELEASE, 2), pa, 0)
	check("not a sweep", owner.snapshot().attacks.is_empty())
	var shell := session.monster_attack_events
	shell.advance(_actor(RELEASE), ma, 0)
	check("not a shell24 record 1", shell.snapshot().attacks.is_empty())

func _training() -> void:
	combat.reset()
	var state := _actor(RELEASE, 1, 125)
	var point := AttackEvents.world_point(pa.world_pose[14] * Vector3(0, 0, 220), state, 0)
	combat.target_center = point
	check("training S0 inactive", combat.tick(state, pa, 0).is_empty() and combat.target_hp == 500)
	var hits := combat.tick(state, pa, 0)
	check("training S1 hit, multiply before trunc", hits.size() == 1 and hits[0].event == "hit" and hits[0].damage == 86 and hits[0].attack_scale == 125 and _matches(hits[0], RELEASE))
	for t in range(60):
		combat.tick(state, pa, 0)
	check("training stationary, no duplicate damage", combat.target_center == point and combat.hits == 1 and combat.target_hp == 414 and combat.total_damage == 86)
	check("original scale and trunc", combat.damage_for(1) == 46 and combat.damage_for(1, 125) == 57 and combat.damage_for(91, 110) == 71 and combat.damage_for(93, 130) == 143)
	check("feedback agrees with applied damage", combat.damage_for(1, 125, 1.5) == combat.last_damage and combat.damage_for(2, 100, 6.0) == 36)
	check("scale remains a byte", combat.damage_for(1, 0, 6.0) == 1 and combat.damage_for(1, 255, 6.0) == 703 and combat.damage_for(1, 256, 1.0) == 0)
	check("unsafe feedback rejected", combat.damage_for(1, 100, INF) == 0 and combat.damage_for(1, 100, NAN) == 0 and combat.damage_for(1, 100, 6.01) == 0)
	for bound in [1.0, 6.0]:
		combat.reset()
		var fields := {"upswing_power":bound, "upswing_stagger":bound, "upswing_tier":0 if bound == 1.0 else 3, "upswing_delay":0}
		state = _actor(fields)
		combat.tick(state, pa, 0)
		state.events.clear()
		hits = combat.tick(state, pa, 0)
		check("release boundary %s retained without notification" % bound, hits.size() == 1 and _matches(hits[0], fields) and hits[0].damage == int(46 * bound))

func _hunt(label: String, fields: Dictionary, offset := false, hp := 1000) -> void:
	session.reset()
	session.offset_enabled = offset
	player.release = fields
	monster.state.hp = hp
	pa.tick(0)
	ma.tick(0)
	var trace := {"damage":[], "offset":[], "incoming":[], "reactions":[], "rage":[]}
	for t in range(1, 86):
		monster.ai_enabled = t >= 37
		var held := HunterController.TRIANGLE if t <= 3 else HunterController.TRIANGLE | HunterController.CIRCLE if t == 33 else 0
		var result := session.tick({"held":held, "direction":player.state.yaw})
		for event in result.events:
			match event.event:
				"monster_damage":
					trace.damage.append([t, event.damage, event.applied_damage])
					check(label + " hunt contact fields", _matches(event, fields) and event.attack_scale == 100)
				"offset": trace.offset.append(t)
				"incoming_contact": trace.incoming.append(t)
				"monster_reaction": trace.reactions.append([t, event.reaction])
				"monster_rage": trace.rage.append(t)
	trace.hp = monster.state.hp
	trace.player_hp = player.state.hp
	hunts[label] = trace

func _hunts() -> void:
	# Record 1 spawns at 34. Align release with the first real charge contact at 76.
	var release := RELEASE.merged({"upswing_delay":41}, true)
	_hunt("tap", {})
	check("tap keeps original trade", hunts.tap.damage == [[76, 46, 46]] and hunts.tap.reactions.is_empty() and hunts.tap.player_hp == 80)
	_hunt("normal", release.merged({"upswing_stagger":1.0}, true))
	_hunt("light", release)
	check("stagger alone changes reaction, not HP or rage", hunts.normal.reactions.is_empty() and hunts.light.reactions == [[77, "hit"]] and hunts.light.damage == [[76, 69, 69]] and hunts.normal.hp == 931 and hunts.light.hp == 931 and hunts.light.rage.is_empty())
	_hunt("down", release.merged({"upswing_stagger":4.0}, true))
	check("real down threshold without extra HP damage", hunts.down.reactions == [[77, "down"]] and hunts.down.hp == 931 and hunts.down.rage.is_empty())
	_hunt("clash", release, true)
	check("offset still cancels incoming once", hunts.clash.offset == [76] and hunts.clash.incoming.is_empty() and hunts.clash.player_hp == 100 and hunts.clash.damage == [[76, 69, 69]])
	_hunt("lethal", release, true, 60)
	check("death beats offset and stagger", hunts.lethal.damage == [[76, 69, 60]] and hunts.lethal.reactions == [[77, "death"]] and hunts.lethal.offset.is_empty() and hunts.lethal.incoming.is_empty())
