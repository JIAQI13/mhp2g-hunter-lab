class_name GiantHuntSession
extends RefCounted

# Independent, meter-based sandbox rules; no scene, physics server or network owner.
const DT := 1.0 / 30.0
const LIMIT := 45.0
const GIANT_SCALE := 4.0
# Standing4x geometry: x≈±2.5m, z≈[-3.3,5.7]m. Explicit lab capsule.
const BODY_RADIUS := 2.3
const BODY_HALF_LENGTH := 2.2
const BODY_FORWARD_OFFSET := 1.0
const HUNTER_RADIUS := 0.65
const GRAVITY := 18.0
const LAND_PROTECTION := 24
const CHARGE_SPEED := 32.0
const CHARGE_TICKS := 36
const WINDUP_TICKS := 27
var players: Array[Dictionary] = []
var monster: Dictionary = {}
var tick_id := 0
var generation := 0
var attack_id := 0
var charge_hits: Dictionary = {}
var events: Array[Dictionary] = []
var max_charge_hits := 0
var last_charge_hits := 0
var peak_air := 0
var peak_batch := 0
var status := "hunting"
var paused := false
var seed_value := 1045
var spawn_rotation := Basis.IDENTITY
var monster_steps := 0
var player_steps := 0
var damage := 46
var combat := HunterCombat.new()
var controlled := 0
var local_controller: HunterController
var local_animator: HunterAnimator
var local_snapshot: Dictionary = {}
var local_lift := 0.055
var controller_steps := 0
var last_player_damage := 0
var _animation_data: Dictionary = {}
var _pending_launch: Dictionary = {}
var _pending_contact := false
const ARMOR_HP := 600
const WALL_STAGGER_TICKS := 150
const PILLAR_RADIUS := 1.1
var obstacle_position := Vector3.ZERO
var armor_hp := ARMOR_HP
var armor_broken := false
var last_region := "BODY"
var last_multiplier := 1.0
var wall_contacts := 0
var breaks := 0
var charge_leg := 0
var special := SandboxSpecial.new()
var special_index := 0
var specials_seen: Dictionary = {}
var next_special_tick := 240
var boss_animator := HunterAnimator.new()
var boss_clip := -1
var boss_lift := 0.0
var head_local := Transform3D.IDENTITY
var head_radius := 1.15
var flash_ticks := 0
var mud_local_offset := Vector3.ZERO
var break_effect: Dictionary = {}
var mud_patch := PackedVector3Array()
const OBSTACLE_ID := "arena_rock_01"
const OBSTACLE_HEIGHT := 2.2
const SPECIAL_GAP := 150

func configure(source: Dictionary, count: int = 16, seed_number: int = 1045, animation_data: Dictionary = {}, spawn_yaw: float = 0.0) -> bool:
	if not combat.configure(source):
		return false
	damage = combat.damage_for(1)
	_animation_data = animation_data
	if _animation_data.is_empty():
		var source_animator := HunterAnimator.new()
		if not source_animator.load_data():
			return false
		_animation_data = source_animator.data
	if not boss_animator.load_data("res://assets/bulldrome_data.json"):
		return false
	boss_lift = -float(boss_animator.data.mesh.standing_min_y) * 0.01
	# Source bone10 is head base, bone11 is snout (+Z), not the rear legs12/15.
	var head_points: Array[Vector3] = []
	var head_bone: Transform3D = boss_animator.world_pose[10]
	for surface in boss_animator.data.mesh.surfaces:
		for vertex in surface.vertices:
			for influence in vertex:
				if int(influence.bone) == 10 and influence.weight >= 0.5:
					var bind: Array = influence.local_bind
					head_points.append(head_bone * Vector3(bind[0], bind[1], bind[2]))
	head_points.sort_custom(func(a: Vector3, b: Vector3): return a.y > b.y)
	var scalp := Vector3.ZERO
	var scalp_count := maxi(1, head_points.size() / 4)
	for i in range(scalp_count):
		scalp += head_points[i]
	scalp /= scalp_count
	mud_local_offset = head_bone.affine_inverse() * scalp * 0.01 * GIANT_SCALE
	mud_patch.clear()
	for surface in boss_animator.data.mesh.surfaces:
		var points: Array[Vector3] = []
		var head_weights: Array[float] = []
		for vertex in surface.vertices:
			var point := Vector3.ZERO
			var weight := 0.0
			for influence in vertex:
				var bind: Array = influence.local_bind
				point += (boss_animator.world_pose[int(influence.bone)] * Vector3(bind[0],bind[1],bind[2])) * influence.weight
				if int(influence.bone) == 10:
					weight += influence.weight
			points.append(point)
			head_weights.append(weight)
		for i in range(0, surface.indices.size(), 3):
			var a: int = surface.indices[i]
			var b: int = surface.indices[i+1]
			var c: int = surface.indices[i+2]
			var center := (points[a]+points[b]+points[c])/3.0
			if minf(head_weights[a],minf(head_weights[b],head_weights[c])) < 0.5 or center.y < scalp.y-22.0:
				continue
			var normal := (points[b]-points[a]).cross(points[c]-points[a]).normalized()
			if normal.dot(center-head_bone.origin) < 0:
				normal = -normal
			for index in [a,b,c]:
				var local: Vector3 = head_bone.affine_inverse() * (points[index]+normal*3.0)
				mud_patch.append(local*0.01*GIANT_SCALE-mud_local_offset)
	special.arena_half = 40.0
	special.slam_arena_half = 39.0
	special.slam.height = 12.0
	special.slam.radius = 5.0
	special.slam.track_speed = 0.16
	special.slam.ascent_budget = 2.4
	special.slam.track_budget = 4.0
	special.slam.landing_speed = 0.5
	special.moves.stink.radius = 3.0
	special.stink_offset = Vector3(0, 1.0, -3.5)
	special.moves.tusk.range = 24.0
	special.moves.tusk.speed = 1.0
	special.moves.tusk.ttl = 24
	special.moves.tusk.active = 26
	special.laser_length = 30.0
	seed_value = seed_number
	spawn_rotation = Basis(Vector3.UP, spawn_yaw)
	reset(count)
	return true

func reset(count: int = 16) -> void:
	generation += 1
	tick_id = 0
	monster_steps = 0
	player_steps = 0
	controller_steps = 0
	last_player_damage = 0
	armor_hp = ARMOR_HP
	armor_broken = false
	last_region = "BODY"
	last_multiplier = 1.0
	wall_contacts = 0
	breaks = 0
	charge_leg = 0
	special.reset()
	special_index = 0
	specials_seen.clear()
	next_special_tick = 240
	boss_clip = -1
	flash_ticks = 0
	break_effect.clear()
	obstacle_position = spawn_rotation * Vector3(-1.4, 0, -7.0)
	_pending_launch.clear()
	combat.attack_events.reset()
	players.clear()
	charge_hits.clear()
	events.clear()
	max_charge_hits = 0
	last_charge_hits = 0
	peak_air = 0
	peak_batch = 0
	status = "hunting"
	paused = false
	monster = {"position": spawn_rotation * Vector3(0, 0, -19), "direction": spawn_rotation * Vector3.BACK,
		"phase": "windup", "remaining": WINDUP_TICKS, "hp": 24000, "max_hp": 24000,
		"target": Vector3(0, 0, 2), "attack_id": 0, "generation": generation}
	var columns := ceili(sqrt(float(count)))
	for i in range(count):
		players.append({"identity": i, "generation": generation, "position": spawn_rotation * Vector3((i % columns - (columns - 1) * 0.5) * 1.8, 0, (i / columns) * 1.4),
			"velocity": Vector3.ZERO, "hp": 180, "max_hp": 180, "mode": "ground",
			"recovery": 0, "protection": 0, "action": "idle", "action_ticks": 0,
			"cooldown": i % 11, "yaw": 0.0, "landings": 0, "hits": 0, "attacks": 0})
	if controlled >= count:
		controlled = 0
	_bind_controller()
	_begin_charge()
	_step_boss_pose(false)

# At possession boundaries HP transfers once; while possessed p.hp is a read mirror.
func set_controlled(identity: int) -> bool:
	if identity < -1 or identity >= players.size() or _pending_contact or not _pending_launch.is_empty():
		return false
	if identity >= 0 and (players[identity].hp <= 0 or players[identity].mode != "ground"):
		return false
	if controlled >= 0 and players[controlled].mode in ["air", "recover", "dive"]:
		return false
	if identity == controlled:
		return true
	controlled = identity
	_bind_controller()
	return true

func _bind_controller() -> void:
	_pending_contact = false
	combat.attack_events.reset()
	local_snapshot = {}
	local_controller = null
	local_animator = null
	if controlled < 0 or _animation_data.is_empty():
		return
	var p: Dictionary = players[controlled]
	local_animator = HunterAnimator.new()
	local_animator.use_shared_data(_animation_data)
	local_controller = HunterController.new()
	local_controller.configure(local_animator)
	local_controller.state.position = p.position * 100.0
	local_controller.state.yaw = int(round(p.yaw * 65536.0 / TAU)) & 65535
	local_controller.state.target = local_controller.state.yaw
	local_controller.state.hp = p.hp
	local_controller.state.hp_max = p.max_hp
	p.action = "idle"
	p.action_ticks = 0
	local_snapshot = local_controller.state.duplicate(true)

func respawn(identity: int) -> void:
	var p: Dictionary = players[identity]
	generation += 1
	p.generation = generation
	p.position = Vector3(12, 0, 12)
	p.velocity = Vector3.ZERO
	p.hp = p.max_hp
	p.mode = "ground"
	p.recovery = 0
	p.protection = LAND_PROTECTION
	p.action = "idle"
	p.action_ticks = 0
	p.cooldown = 0
	if identity == controlled:
		_pending_launch.clear()
		_bind_controller()

func cancel_charge() -> void:
	charge_hits.clear()
	special.cancel()
	monster.phase = "cancel_landing" if special.airborne() else "recover"
	monster.remaining = 45

func _choose_target() -> Dictionary:
	# The real player is the visible lure; fallback is an identified living hunter.
	var preferred := controlled
	if preferred >= 0 and players[preferred].hp > 0 and players[preferred].mode == "ground":
		return players[preferred]
	for p in players:
		if p.hp > 0 and p.mode == "ground":
			return p
	return {}

func _lock_target() -> void:
	var p := _choose_target()
	monster.target = p.position if not p.is_empty() else monster.position + monster.direction * 10
	monster.target_identity = p.get("identity", -1)
	monster.target_generation = p.get("generation", -1)
	var delta: Vector3 = monster.target - monster.position
	delta.y = 0
	monster.locked_direction = delta.normalized() if delta.length_squared() > 0.001 else monster.direction

func _begin_charge() -> void:
	attack_id += 1
	monster.attack_id = attack_id
	charge_hits.clear()
	last_charge_hits = 0
	charge_leg = 1
	_lock_target()
	monster.direction = monster.locked_direction
	monster.phase = "windup"
	monster.remaining = 18 if armor_broken else WINDUP_TICKS
	events.append({"event":"charge_windup", "leg":1, "ticks":monster.remaining, "attack_id":attack_id, "target_identity":monster.target_identity, "target_generation":monster.target_generation})

func tick(inputs: Dictionary = {}) -> void:
	if paused:
		return
	tick_id += 1
	events.clear()
	flash_ticks = maxi(0, flash_ticks - 1)
	if not break_effect.is_empty():
		break_effect.remaining -= 1
		if break_effect.remaining <= 0:
			break_effect.clear()
	if status != "hunting":
		# A completed hunt cancels combat, not already-owned ballistic trajectories.
		for p in players:
			if p.identity == controlled or p.mode in ["air", "recover"]:
				var before: Vector3 = p.position
				_step_player(p, {})
				_resolve_obstacle(p, before)
			player_steps += 1
		if special.airborne():
			special.tick()
			monster.position = special.origin
		_step_boss_pose(true)
		monster_steps += 1
		return
	for p in players:
		var before: Vector3 = p.position
		_step_player(p, inputs.get(p.identity, {}))
		_resolve_obstacle(p, before)
		player_steps += 1
	_step_monster()
	_step_boss_pose(true)
	monster_steps += 1
	_ground_separation()
	var air := 0
	var living := 0
	for p in players:
		if p.mode == "air":
			air += 1
		if p.hp > 0:
			living += 1
	peak_air = maxi(peak_air, air)
	if monster.hp <= 0:
		status = "victory"
		cancel_charge()
	elif living == 0:
		status = "defeat"
		cancel_charge()

func _step_player(p: Dictionary, input: Dictionary) -> void:
	if p.identity == controlled and local_controller != null:
		_step_local(p, input)
		return
	if input.get("generation", p.generation) != p.generation:
		input = {}
	p.protection = maxi(0, p.protection - 1)
	if p.mode == "air":
		p.velocity.y -= GRAVITY * DT
		p.position += p.velocity * DT
		_bound(p)
		if p.position.y <= 0:
			p.position.y = 0.0
			p.velocity = Vector3.ZERO
			p.mode = "recover" if p.hp > 0 else "dead"
			p.recovery = 18
			p.protection = LAND_PROTECTION + 18
			p.action = "landing"
			p.landings += 1
			events.append({"event": "land", "identity": p.identity, "generation": p.generation})
		return
	if p.hp <= 0:
		p.mode = "dead"
		p.action = "dead"
		return
	if p.mode == "recover":
		p.recovery -= 1
		if p.recovery <= 0:
			p.mode = "ground"
			p.action = "idle"
		return
	p.cooldown = maxi(0, p.cooldown - 1)
	var strike_target: Vector3 = head_volume().a if monster.phase in ["wall_stagger", "break_recovery"] or armor_broken else monster.position
	# Bots approach a side of the actual head, outside the pillar and body push volume.
	var flank := Vector3(monster.direction.z, 0, -monster.direction.x) * (1.8 if p.identity % 2 == 0 else -1.8)
	strike_target += flank if monster.phase in ["wall_stagger", "break_recovery"] or armor_broken else Vector3.ZERO
	strike_target.y = 0
	var toward: Vector3 = strike_target - p.position
	toward.y = 0
	var distance := toward.length()
	var direction := toward.normalized()
	p.yaw = atan2(direction.x, direction.z)
	if p.action_ticks > 0:
		p.action_ticks -= 1
		if p.action == "attack" and p.action_ticks == 12 and monster.hp > 0:
			bot_strike(p)
		if p.action == "dodge":
			var side := Vector3(direction.z, 0, -direction.x) * (-1.0 if p.identity % 2 == 0 else 1.0)
			p.position += side * 10.0 * DT
		_bound(p)
		return
	var move := Vector3.ZERO
	var wants_attack := false
	var wants_dodge := false
	if not input.is_empty():
		move = input.get("move", Vector3.ZERO)
		wants_attack = input.get("attack", false)
		wants_dodge = input.get("dodge", false)
	else:
		wants_dodge = tick_id > 90 and monster.phase in ["windup", "second_windup"] and monster.remaining < 9 and distance < 12 and (p.identity + attack_id + seed_value) % 3 == 0
		var head_window: bool = monster.phase in ["wall_stagger", "break_recovery"] or armor_broken
		wants_attack = distance < (3.6 if head_window else 7.0) and monster.phase not in ["charge", "second_charge", "special"]
		if distance > (2.5 if head_window else 6.2):
			move = direction
		elif distance < (1.5 if head_window else 5.0):
			move = -direction
		else:
			move = Vector3(direction.z, 0, -direction.x) * (0.2 if p.identity % 2 == 0 else -0.2)
		if special.kind in ["laser", "tusk"] and special.stage == "windup":
			var muzzle: Vector3 = special.mouth()
			muzzle.y = 0
			var end: Vector3 = muzzle + Vector3(special.shot_direction.x, 0, special.shot_direction.z).normalized() * 30.0
			if segment_distance(p.position, muzzle, end) < 1.6:
				move = Vector3(special.shot_direction.z, 0, -special.shot_direction.x) * (1.0 if p.identity % 2 == 0 else -1.0)
				wants_attack = false
		if p.identity == 1 and wall_contacts == 0:
			var behind: Vector3 = obstacle_position + spawn_rotation * Vector3(0, 0, 4.5)
			move = (behind - p.position).limit_length(1.0)
			wants_attack = false
			if monster.phase == "charge":
				move = spawn_rotation * Vector3.RIGHT
	if wants_dodge and p.cooldown == 0:
		p.action = "dodge"
		p.action_ticks = 10
		p.cooldown = 30
	elif wants_attack and p.cooldown == 0:
		p.action = "attack"
		p.action_ticks = 30
		p.cooldown = 84
	else:
		p.position += move.limit_length(1.0) * 5.0 * DT
		p.action = "run" if move.length_squared() > 0.01 else "idle"
	_bound(p)

func _step_local(p: Dictionary, input: Dictionary) -> void:
	if input.get("generation", p.generation) != p.generation:
		input = {}
	p.protection = maxi(0, p.protection - 1)
	var danger: Vector3 = monster.position - p.position
	local_controller.danger_enabled = status == "hunting" and monster.phase in ["windup", "charge"] and danger.length() < 18.0
	local_controller.danger_yaw = int(round(atan2(danger.x, danger.z) * 65536.0 / TAU)) & 65535
	# Lab launch owns world translation, source recovery still owns animation/HP.
	var constrained: bool = p.mode in ["air", "recover"] or not _pending_launch.is_empty() or status != "hunting"
	local_controller.state.position = p.position * 100.0
	local_snapshot = local_controller.tick(0 if constrained else int(input.get("held", 0)),
		0 if constrained else int(input.get("mag", 0)), int(input.get("direction", local_controller.state.yaw)),
		0 if constrained else int(input.get("bits", 0)))
	controller_steps += 1
	_pending_contact = false
	p.hp = local_snapshot.hp
	p.yaw = int(local_snapshot.yaw) * TAU / 65536.0
	p.action = local_controller.observable_action()
	for event in local_snapshot.get("events", []):
		if event.event in ["player_damage", "player_guard", "player_dead", "attack_spawn"]:
			var observed: Dictionary = event.duplicate(true)
			observed.identity = p.identity
			events.append(observed)
	if not _pending_launch.is_empty():
		p.velocity = _pending_launch.velocity
		p.mode = "air"
		p.action = "launched"
		_pending_launch.clear()
		events.append({"event":"launch", "identity":p.identity, "generation":p.generation, "attack_id":attack_id, "hp":p.hp})
	if p.mode == "air":
		p.velocity.y -= GRAVITY * DT
		p.position += p.velocity * DT
		_bound(p)
		if p.position.y <= 0:
			p.position.y = 0.0
			p.velocity = Vector3.ZERO
			p.mode = "recover" if p.hp > 0 else "dead"
			p.recovery = 18
			p.protection = LAND_PROTECTION + 18
			p.landings += 1
			events.append({"event":"land", "identity":p.identity, "generation":p.generation})
	elif p.mode == "recover":
		p.recovery = maxi(0, p.recovery - 1)
		if p.recovery == 0 and not local_controller.is_recovering():
			p.mode = "ground"
	elif p.hp <= 0:
		p.mode = "dead"
	else:
		p.position = local_snapshot.position * 0.01
		p.mode = "dive" if local_snapshot.air280 == 2 else "ground"
		_bound(p)
	local_controller.state.position = p.position * 100.0
	local_snapshot.position = local_controller.state.position
	local_snapshot.alive = p.hp > 0 and p.mode == "ground" and not local_controller.is_recovering() and status == "hunting"
	var targets: Array[Dictionary] = [{"identity":"giant_boar", "generation":monster.generation, "eligible":monster.hp > 0 and status == "hunting", "volumes":hurt_volumes()}]
	for contact in combat.attack_events.tick(local_snapshot, local_animator, local_lift, targets):
		if monster.hp <= 0:
			break
		if not obstacle_blocks(p.position + Vector3.UP, contact.position):
			last_player_damage = apply_hunter_damage(p, combat.damage_for(contact.record, contact.attack_scale), contact.get("target_region", "BODY"), contact)

func head_transform() -> Transform3D:
	var yaw := atan2(monster.direction.x, monster.direction.z)
	return Transform3D(Basis(Vector3.UP, yaw), monster.position) * head_local

func mud_transform() -> Transform3D:
	var bone: Transform3D = boss_animator.world_pose[10]
	var local := Transform3D(bone.basis, (bone.origin * 0.01 + Vector3.UP * boss_lift) * GIANT_SCALE)
	var actor := Transform3D(Basis(Vector3.UP, atan2(monster.direction.x, monster.direction.z)), monster.position)
	return actor * local * Transform3D(Basis.IDENTITY, mud_local_offset)

func head_volume() -> Dictionary:
	var bone: Transform3D = boss_animator.world_pose[10]
	var base: Vector3 = monster.position + ((bone.origin * 0.01 + Vector3.UP * boss_lift) * GIANT_SCALE).rotated(Vector3.UP, atan2(monster.direction.x, monster.direction.z))
	return {"kind":"capsule", "a":head_transform().origin, "b":base, "radius":head_radius, "region":"HEAD"}

func hurt_volumes() -> Array[Dictionary]:
	var a: Vector3 = monster.position + monster.direction * (BODY_FORWARD_OFFSET - BODY_HALF_LENGTH) + Vector3.UP * 1.6
	var b: Vector3 = monster.position + monster.direction * (BODY_FORWARD_OFFSET + BODY_HALF_LENGTH) + Vector3.UP * 1.6
	return [head_volume(), {"kind":"capsule", "a":a, "b":b, "radius":BODY_RADIUS, "region":"BODY"}]

func apply_hunter_damage(p: Dictionary, base: int, region: String, contact: Dictionary = {}) -> int:
	var multiplier := 1.0
	if region == "HEAD":
		multiplier = 1.65 if armor_broken else (1.0 if monster.phase == "wall_stagger" else 0.35)
		if monster.phase == "wall_stagger" and armor_broken:
			multiplier *= 1.1
	var applied := maxi(1, int(floor(base * multiplier)))
	last_region = region
	last_multiplier = multiplier
	monster.hp = maxi(0, monster.hp - applied)
	p.attacks += 1
	flash_ticks = 6
	contact.merge({"event":"hunter_hit", "identity":p.identity, "generation":p.generation, "target_identity":"giant_boar", "target_generation":monster.generation, "target_region":region, "base_damage":base, "multiplier":multiplier, "damage":applied, "hp":monster.hp}, true)
	events.append(contact)
	if region == "HEAD" and not armor_broken:
		var part_scale := 1.0 if monster.phase == "wall_stagger" else 0.15
		if p.identity != controlled:
			part_scale *= 0.6
		armor_hp = maxi(0, armor_hp - maxi(1, int(base * part_scale)))
		if armor_hp == 0:
			armor_broken = true
			breaks += 1
			break_effect = {"origin":mud_transform().origin, "remaining":30}
			# Cancel rush continuation; an airborne slam must land without a hit first.
			cancel_charge()
			if not special.airborne():
				monster.phase = "break_recovery"
				monster.remaining = 90
			flash_ticks = 18
			events.append({"event":"head_broken", "part":"mud_armor", "breaks":breaks, "weakpoint_multiplier":1.65, "position":break_effect.origin})
	return applied

func bot_strike(p: Dictionary) -> void:
	# Explicit deterministic bot strike capsule, not a claim of source sword skin contacts.
	var forward := Vector3(sin(p.yaw), 0, cos(p.yaw))
	var strike := {"kind":"capsule", "a":p.position+Vector3.UP*1.0, "b":p.position+Vector3.UP*1.0+forward*3.0, "radius":0.45}
	if obstacle_blocks(strike.a, strike.b):
		return
	for hurtbox in hurt_volumes():
		if AttackEvents.volumes_intersect(strike, hurtbox):
			apply_hunter_damage(p, damage, hurtbox.region, {"attack_id":p.attacks+1, "geometry":"deterministic_bot_strike", "position":strike.b})
			return

func _step_boss_pose(advance: bool) -> void:
	var clip := 1001
	match monster.phase:
		"windup", "second_windup", "charge", "second_charge": clip = 1015
		"recover", "brake": clip = 1016
		"wall_stagger": clip = 1062 if monster.remaining > 135 else 1063
		"break_recovery": clip = 1063 if monster.remaining > 30 else 1066
	if status == "victory":
		clip = 1064
	if clip != boss_clip:
		boss_animator.set_animation(clip, 0, 0)
		boss_clip = clip
	if advance:
		boss_animator.tick(0.5 if monster.phase in ["windup", "second_windup"] else 2.0)
	# Same full source bone matrix and lift as BulldromeView; 4x is display size only.
	var bone: Transform3D = boss_animator.world_pose[11]
	head_local = Transform3D(bone.basis, (bone.origin * 0.01 + Vector3.UP * boss_lift) * GIANT_SCALE)

static func ray_circle_toi(before: Vector3, after: Vector3, center: Vector3, radius: float) -> float:
	var delta := after - before
	delta.y = 0
	var relative := before - center
	relative.y = 0
	var c := relative.length_squared() - radius * radius
	if c <= 0:
		return 0.0
	var a := delta.length_squared()
	var b := relative.dot(delta)
	var discriminant := b * b - a * c
	if a < 0.000001 or discriminant < 0:
		return INF
	var t := (-b - sqrt(discriminant)) / a
	return t if t >= 0.0 and t <= 1.0 else INF

func obstacle_toi(before: Vector3, after: Vector3) -> float:
	var front: Vector3 = monster.direction * (BODY_FORWARD_OFFSET + BODY_HALF_LENGTH)
	var rear: Vector3 = before + monster.direction * (BODY_FORWARD_OFFSET - BODY_HALF_LENGTH)
	if segment_distance(obstacle_position, rear, before + front) <= BODY_RADIUS + PILLAR_RADIUS:
		return 0.0
	return ray_circle_toi(before + front, after + front, obstacle_position, BODY_RADIUS + PILLAR_RADIUS)

func rush_step(before: Vector3, proposed: Vector3) -> void:
	if monster.phase in ["wall_stagger", "break_recovery"]:
		return
	var contact_t := obstacle_toi(before, proposed)
	var stop: Vector3 = before.lerp(proposed, contact_t) if is_finite(contact_t) else proposed
	# Contacts along the traversed segment happen first; no damage beyond the wall.
	monster.position = stop
	sweep_charge(before, stop)
	if is_finite(contact_t):
		monster.phase = "wall_stagger"
		monster.remaining = WALL_STAGGER_TICKS
		wall_contacts += 1
		charge_hits.clear()
		events.append({"event":"wall_collision", "obstacle_identity":OBSTACLE_ID, "attack_id":attack_id, "leg":charge_leg, "position":stop, "toi":contact_t, "stagger_ticks":WALL_STAGGER_TICKS})

func obstacle_blocks(a: Vector3, b: Vector3) -> bool:
	var t := ray_circle_toi(a, b, obstacle_position, PILLAR_RADIUS)
	if not is_finite(t):
		return false
	var height := lerpf(a.y, b.y, t)
	return height >= 0.0 and height <= OBSTACLE_HEIGHT

func _resolve_obstacle(p: Dictionary, before: Vector3) -> void:
	if minf(before.y, p.position.y) > OBSTACLE_HEIGHT + HUNTER_RADIUS:
		return
	var radius := PILLAR_RADIUS + HUNTER_RADIUS
	var t := ray_circle_toi(before, p.position, obstacle_position, radius)
	if is_finite(t):
		var contact: Vector3 = before.lerp(p.position, t)
		if contact.y > OBSTACLE_HEIGHT + HUNTER_RADIUS:
			return
		var normal: Vector3 = contact - obstacle_position
		normal.y = 0
		normal = normal.normalized() if normal.length_squared() > 0.001 else Vector3.RIGHT
		var remaining: Vector3 = p.position - contact
		p.position = contact + remaining - normal * minf(remaining.dot(normal), 0.0)
		p.velocity -= normal * minf(p.velocity.dot(normal), 0.0)
	var delta: Vector3 = p.position - obstacle_position
	delta.y = 0
	if delta.length() < radius:
		var normal := delta.normalized() if delta.length_squared() > 0.001 else Vector3.RIGHT
		p.position.x = obstacle_position.x + normal.x * radius
		p.position.z = obstacle_position.z + normal.z * radius
	if p.identity == controlled and local_controller != null:
		local_controller.state.position = p.position * 100.0
		local_snapshot.position = local_controller.state.position

func _bound(p: Dictionary) -> void:
	for axis in [0, 2]:
		if absf(p.position[axis]) > LIMIT - HUNTER_RADIUS:
			p.position[axis] = clampf(p.position[axis], -LIMIT + HUNTER_RADIUS, LIMIT - HUNTER_RADIUS)
			p.velocity[axis] = 0.0

static func segment_distance(point: Vector3, a: Vector3, b: Vector3) -> float:
	var delta := b - a
	var t := clampf((point - a).dot(delta) / delta.length_squared(), 0.0, 1.0) if delta.length_squared() > 0.000001 else 0.0
	return point.distance_to(a + delta * t)

func _begin_special() -> void:
	var order := ["slam", "stink", "laser", "tusk"]
	var move: String = order[special_index % order.size()]
	special_index += 1
	_lock_target()
	var facing: Vector3 = monster.locked_direction
	if move == "stink":
		facing = -facing
	monster.direction = facing
	monster.phase = "special"
	_step_boss_pose(false)
	var angle := atan2(facing.x, facing.z)
	special.mouth_offset = (head_transform().origin - monster.position).rotated(Vector3.UP, -angle)
	special.laser_offset = special.mouth_offset
	special.aim_point = monster.target + Vector3.UP * 1.0
	special.begin(move, monster.position * 100.0, int(round(angle * 65536.0 / TAU)))
	attack_id += 1
	monster.attack_id = attack_id
	charge_hits.clear()
	specials_seen[move] = specials_seen.get(move, 0) + 1
	events.append({"event":"special_begin", "special":move, "attack_id":attack_id, "profile":"giant_meter_arena40"})

func _step_special() -> void:
	var observed: Variant = null
	var identity: int = monster.get("target_identity", -1)
	if identity >= 0 and players[identity].generation == monster.target_generation and players[identity].hp > 0:
		observed = players[identity].position * 100.0
	var kind := special.kind
	special.tick(observed)
	if kind == "slam":
		monster.position = special.origin
		monster.direction = Vector3.BACK.rotated(Vector3.UP, special.yaw * TAU / 65536.0)
	var targets: Array[Dictionary] = []
	for p in players:
		var eligible := _contact_eligible(p)
		targets.append({"identity":p.identity, "generation":p.generation, "eligible":eligible, "volumes":[{"kind":"capsule", "a":p.position+Vector3.UP*0.45, "b":p.position+Vector3.UP*1.4, "radius":HUNTER_RADIUS}]})
	for contact in special.contacts(targets):
		var p: Dictionary = players[contact.target_identity]
		var away: Vector3 = p.position - monster.position
		away.y = 0
		away = away.normalized() if away.length_squared() > 0.001 else Vector3.RIGHT
		var launch := away * 8.0 + Vector3.UP * 10.0 if kind == "slam" else Vector3.ZERO
		contact.status = _submit_incoming(p, contact.damage, contact.impact, away, launch)
		if contact.status == "rejected":
			continue
		contact.event = "special_contact"
		contact.identity = p.identity
		contact.generation = p.generation
		events.append(contact)
	if special.kind.is_empty():
		monster.position.y = 0.0
		monster.phase = "recover"
		monster.remaining = 45
		next_special_tick = tick_id + SPECIAL_GAP

func _contact_eligible(p: Dictionary) -> bool:
	if p.hp <= 0 or p.mode != "ground" or p.protection > 0 or (p.action == "dodge" and p.action_ticks > 3):
		return false
	return p.identity != controlled or (not _pending_contact and local_controller.attack_collision_allowed() and not local_controller.is_recovering() and local_controller.state.air280 == 0)

func _submit_incoming(p: Dictionary, amount: int, impact: int, direction: Vector3, launch: Vector3) -> String:
	if not _contact_eligible(p):
		return "rejected"
	var result := "pending"
	if p.identity == controlled:
		var yaw := int(round(atan2(direction.x, direction.z) * 65536.0 / TAU)) & 65535
		var queued := local_controller.queue_incoming(amount, impact, yaw)
		if queued.status not in ["pending", "guarded"] or queued.get("duplicate", false):
			return "rejected"
		_pending_contact = true
		result = queued.status
		if result == "pending" and launch != Vector3.ZERO:
			_pending_launch = {"velocity":launch}
	else:
		p.hp = maxi(0, p.hp - amount)
		if launch != Vector3.ZERO:
			p.velocity = launch
			p.mode = "air"
			p.action = "launched"
			p.action_ticks = 0
		elif p.hp == 0:
			p.mode = "dead"
			p.action = "dead"
	p.hits += 1
	return result

func _step_monster() -> void:
	if monster.hp <= 0:
		return
	if monster.phase in ["special", "cancel_landing"]:
		_step_special()
		return
	monster.remaining -= 1
	if monster.phase in ["windup", "second_windup"]:
		if monster.remaining <= 0:
			monster.phase = "second_charge" if charge_leg == 2 else "charge"
			monster.remaining = CHARGE_TICKS
			events.append({"event":"charge_leg", "leg":charge_leg, "attack_id":attack_id})
	elif monster.phase in ["charge", "second_charge"]:
		var before: Vector3 = monster.position
		var proposed: Vector3 = before + monster.direction * CHARGE_SPEED * DT
		proposed.x = clampf(proposed.x, -39.0, 39.0)
		proposed.z = clampf(proposed.z, -39.0, 39.0)
		rush_step(before, proposed)
		if monster.phase == "wall_stagger":
			return
		if monster.remaining <= 0 or before == proposed:
			if armor_broken and charge_leg == 1:
				monster.phase = "brake"
				monster.remaining = 20
				monster.brake_direction = monster.direction
				_lock_target()
				events.append({"event":"charge_brake", "ticks":20, "attack_id":attack_id})
			else:
				monster.phase = "recover"
				monster.remaining = 55
	elif monster.phase == "brake":
		var angle := atan2(monster.direction.x, monster.direction.z)
		var wanted := atan2(monster.locked_direction.x, monster.locked_direction.z)
		monster.direction = Vector3.BACK.rotated(Vector3.UP, rotate_toward(angle, wanted, PI / 20.0))
		var before: Vector3 = monster.position
		var proposed: Vector3 = before + monster.brake_direction * CHARGE_SPEED * DT * float(monster.remaining) / 20.0
		proposed.x = clampf(proposed.x, -39.0, 39.0)
		proposed.z = clampf(proposed.z, -39.0, 39.0)
		# Braking is non-damaging inertia, but the real capsule still collides with the pillar.
		var toi := obstacle_toi(before, proposed)
		monster.position = before.lerp(proposed, toi) if is_finite(toi) else proposed
		if is_finite(toi):
			monster.phase = "wall_stagger"
			monster.remaining = WALL_STAGGER_TICKS
			wall_contacts += 1
			charge_hits.clear()
			events.append({"event":"wall_collision", "obstacle_identity":OBSTACLE_ID, "attack_id":attack_id, "leg":1, "position":monster.position, "stagger_ticks":WALL_STAGGER_TICKS})
		elif monster.remaining <= 0:
			charge_leg = 2
			monster.direction = monster.locked_direction
			monster.phase = "second_windup"
			monster.remaining = 18
			events.append({"event":"charge_windup", "leg":2, "ticks":18, "attack_id":attack_id})
	elif monster.phase == "recover":
		# Physically sidestep the pillar after a wall reaction; don't re-aim into it forever.
		if monster.position.distance_to(obstacle_position) < 10.0:
			monster.position += Vector3(monster.direction.z, 0, -monster.direction.x) * 0.14
		if monster.remaining <= 0:
			if tick_id >= next_special_tick:
				_begin_special()
			else:
				_begin_charge()
	elif monster.remaining <= 0:
		monster.phase = "recover"
		monster.remaining = 45

# Translating capsule, collinear locked sweep. Hurt volume is an upright ground capsule.
func sweep_charge(before: Vector3, after: Vector3) -> void:
	var rear: Vector3 = before + monster.direction * (BODY_FORWARD_OFFSET - BODY_HALF_LENGTH)
	var front: Vector3 = after + monster.direction * (BODY_FORWARD_OFFSET + BODY_HALF_LENGTH)
	var simultaneous := 0
	for p in players:
		if not _contact_eligible(p) or charge_hits.get(p.identity, -1) == p.generation:
			continue
		if segment_distance(p.position, rear, front) > BODY_RADIUS + HUNTER_RADIUS:
			continue
		var away: Vector3 = p.position - before
		away.y = 0
		var impulse: Vector3 = (away.normalized() + monster.direction * 0.6).normalized()
		var result := _submit_incoming(p, 28, 28, away, impulse * 11.0 + Vector3.UP * 12.0)
		if result == "rejected":
			continue
		charge_hits[p.identity] = p.generation
		if p.identity == controlled:
			events.append({"event":"incoming_contact", "identity":p.identity, "status":result, "attack_id":attack_id})
		else:
			events.append({"event":"launch", "identity":p.identity, "generation":p.generation, "attack_id":attack_id, "hp":p.hp})
		if result != "guarded":
			simultaneous += 1
	last_charge_hits = charge_hits.size()
	max_charge_hits = maxi(max_charge_hits, last_charge_hits)
	peak_batch = maxi(peak_batch, simultaneous)
	if simultaneous > 0:
		events.append({"event": "charge_batch", "count": simultaneous, "attack_id": attack_id})

func _ground_separation() -> void:
	for i in range(players.size()):
		var p: Dictionary = players[i]
		if p.mode != "ground" or p.hp <= 0:
			continue
		# No ground body push while charging (the sweep owns contacts), never push air.
		if monster.position.y <= 0.1 and monster.phase not in ["charge", "second_charge", "wall_stagger", "break_recovery"]:
			var a: Vector3 = monster.position + monster.direction * (BODY_FORWARD_OFFSET - BODY_HALF_LENGTH)
			var b: Vector3 = monster.position + monster.direction * (BODY_FORWARD_OFFSET + BODY_HALF_LENGTH)
			var line: Vector3 = b - a
			var nearest: Vector3 = a + line * clampf((p.position - a).dot(line) / line.length_squared(), 0, 1)
			var diff: Vector3 = p.position - nearest
			if diff.length() < BODY_RADIUS + HUNTER_RADIUS:
				p.position = nearest + (diff.normalized() if diff.length() > 0.01 else Vector3.RIGHT) * (BODY_RADIUS + HUNTER_RADIUS)
		for j in range(i + 1, players.size()):
			var q: Dictionary = players[j]
			if q.mode != "ground" or q.hp <= 0:
				continue
			var diff: Vector3 = p.position - q.position
			if diff.length() < HUNTER_RADIUS * 2:
				var push := (diff.normalized() if diff.length() > 0.001 else Vector3.RIGHT) * (HUNTER_RADIUS * 2 - diff.length()) * 0.5
				p.position += push
				q.position -= push
				_bound(q)
		_bound(p)
	for p in players:
		_resolve_obstacle(p, p.position)
