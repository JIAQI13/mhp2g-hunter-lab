class_name SandboxSpecial
extends RefCounted

const Geometry = preload("res://scripts/attack_events.gd")
const MOVES = {
	"laser":{"windup":36,"active":24,"recovery":30,"damage":20,"impact":20,"radius":0.35},
	"stink":{"windup":30,"active":45,"recovery":30,"damage":12,"impact":5,"radius":2.2},
	"tusk":{"windup":30,"active":20,"recovery":24,"damage":15,"impact":15,"radius":0.22,"half_length":0.45,"speed":0.45,"range":8.0,"ttl":20,"count":1},
	"slam":{"windup":30,"ascent":45,"hover":24,"lock":24,"descent":10,"active":6,"recovery":60,"height":5.0,"track_speed":0.08,"ascent_budget":1.2,"track_budget":2.0,"spin_step":0x1800,"landing_speed":0.25,"radius":2.0,"interval":360,"damage":25,"impact":25},
}
const ARENA_HALF = 10.0
const SLAM = MOVES.slam
# Default profile preserves the original 10m sandbox; giant callers opt in explicitly.
var moves: Dictionary = MOVES.duplicate(true)
var slam: Dictionary = moves.slam
var arena_half := ARENA_HALF
var slam_arena_half := INF
var mouth_offset := Vector3(0, 1.05, 1.35)
var laser_offset := Vector3(0, 1.05, 0.8)
var stink_offset := Vector3(0, 0.7, -1)
var laser_length := 10.0
var aim_point: Variant = null
var shot_direction := Vector3.BACK
var landing_point := Vector3.ZERO
var _base_yaw: int = 0
var _travel: float = 0.0
var cancelled: bool = false
var kind: String = ""
var stage: String = ""
var age: int = 0
var attack_id: int = 0
var origin := Vector3.ZERO
var yaw: int = 0
var _history: Dictionary = {}
# One bounded projectile slot; producer owns motion, history and lifetime, never the view.
var projectile: Dictionary = {}

func airborne() -> bool:
	return kind == "slam" and origin.y > 0.0

func cancel() -> void:
	if airborne():
		cancelled = true
		stage = "landing"
		_history.clear()
	else:
		reset()

func _slam_tick(observed: Variant) -> void:
	if cancelled:
		origin.y = move_toward(origin.y,0.0,slam.landing_speed)
		if origin.y == 0.0:
			reset()
		return
	var lift_tick: int = age-slam.windup
	var lock_tick: int = slam.windup+slam.ascent+slam.hover
	var drop_tick: int = lock_tick+slam.lock
	var impact_tick: int = drop_tick+slam.descent
	if age < slam.windup:
		stage = "windup"
		yaw = (yaw+int(slam.spin_step*float(age)/slam.windup*0.25))&65535
	elif age < lock_tick:
		stage = "ascent" if lift_tick < slam.ascent else "hover"
		origin.y = slam.height*minf(float(lift_tick)/slam.ascent,1.0)
		yaw = (yaw+slam.spin_step)&65535
		var track_limit: float = slam.ascent_budget if stage == "ascent" else slam.track_budget
		if observed is Vector3 and _travel < track_limit:
			var delta: Vector3 = observed*0.01-origin
			delta.y = 0
			var step: Vector3 = delta.limit_length(minf(slam.track_speed,track_limit-_travel))
			var proposed := origin + step
			proposed.x = clampf(proposed.x, -slam_arena_half, slam_arena_half)
			proposed.z = clampf(proposed.z, -slam_arena_half, slam_arena_half)
			_travel += origin.distance_to(proposed)
			origin = proposed
		landing_point = Vector3(origin.x, 0, origin.z)
	elif age < drop_tick:
		if age == lock_tick:
			landing_point = Vector3(origin.x,0,origin.z)
		stage = "locked"
		yaw = (yaw+slam.spin_step)&65535
	elif age < impact_tick:
		stage = "descent"
		origin.y = slam.height*(1.0-float(age-drop_tick)/slam.descent)
		yaw = (yaw+slam.spin_step)&65535
	elif age < impact_tick+slam.active:
		stage = "active"
		origin = landing_point
	elif age < impact_tick+slam.active+slam.recovery:
		stage = "recovery"
		var delta: int = ((_base_yaw-yaw+32768)&65535)-32768
		yaw = (yaw+clampi(delta,-0x1000,0x1000))&65535
	else:
		reset()

func reset() -> void:
	kind = ""
	stage = ""
	age = 0
	_history.clear()
	projectile.clear()
	cancelled = false
	_travel = 0.0
	landing_point = Vector3.ZERO

func begin(move: String, position: Vector3, facing: int) -> bool:
	if not MOVES.has(move):
		return false
	reset()
	kind = move
	stage = "windup"
	origin = position*0.01
	yaw = facing & 65535
	_base_yaw = yaw
	landing_point = Vector3(origin.x,0,origin.z)
	attack_id += 1
	shot_direction = (Vector3(aim_point) - mouth()).normalized() if aim_point is Vector3 else _forward()
	return true

func _forward() -> Vector3:
	return Vector3(0,0,1).rotated(Vector3.UP,yaw*TAU/65536.0)

func mouth() -> Vector3:
	return origin + mouth_offset.rotated(Vector3.UP, yaw * TAU / 65536.0)

func tick(observed: Variant = null) -> void:
	if kind == "":
		return
	age += 1
	if kind == "slam":
		_slam_tick(observed)
		return
	var move: Dictionary = moves[kind]
	if age >= move.windup+move.active+move.recovery:
		reset()
	elif age >= move.windup+move.active:
		stage = "recovery"
		projectile.clear()
	elif age >= move.windup:
		stage = "active"
		if kind == "tusk":
			if age == move.windup:
				var start := mouth()
				var bound: float = arena_half-move.radius-move.half_length
				if maxf(absf(start.x),absf(start.z)) <= bound:
					projectile = {"active":true,"position":start,"previous":start,"age":0,"distance":0.0,"expired":false}
			elif projectile.get("active",false):
				projectile.previous = projectile.position
				projectile.age += 1
				var travel: float = minf(move.speed,move.range-float(projectile.distance))
				var forward := shot_direction
				var bound: float = arena_half-move.radius-move.half_length
				for axis in [0,2]:
					if absf(forward[axis]) > 0.00001:
						travel = minf(travel,maxf(0.0,(signf(forward[axis])*bound-projectile.position[axis])/forward[axis]))
				if forward.y < -0.00001:
					travel = minf(travel, maxf(0.0, (move.radius-projectile.position.y)/forward.y))
				projectile.position += forward*travel
				projectile.distance += travel
				projectile.expired = travel < move.speed or projectile.distance >= move.range or projectile.age >= move.ttl

func volume() -> Dictionary:
	if kind == "" or kind == "tusk":
		return {}
	if kind == "slam":
		return {"kind":"capsule","a":landing_point+Vector3(0,0.4,0),"b":landing_point+Vector3(0,1.2,0),"radius":slam.radius} if stage == "active" else {}
	if kind == "laser":
		var start: Vector3 = origin + laser_offset.rotated(Vector3.UP, yaw * TAU / 65536.0)
		var length := laser_length
		if shot_direction.y < -0.00001:
			length = minf(length, maxf(0.0, (moves.laser.radius-start.y)/shot_direction.y))
		return {"kind":"capsule","a":start,"b":start+shot_direction*length,"radius":moves.laser.radius}
	return {"kind":"sphere","a":origin+stink_offset.rotated(Vector3.UP,yaw*TAU/65536.0),"radius":moves.stink.radius}

func _projectile_sweep() -> Dictionary:
	var extent: Vector3 = shot_direction*moves.tusk.half_length
	return {"kind":"capsule","a":projectile.previous-extent,"b":projectile.position+extent,"radius":moves.tusk.radius}

# One attack-wide target history (one tusk per launch), including multiple hurtboxes.
func contacts(targets: Array[Dictionary]) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if stage != "active" or (kind == "tusk" and not projectile.get("active",false)):
		return result
	var shape: Dictionary = _projectile_sweep() if kind == "tusk" else volume()
	for target in targets:
		var identity: Variant = target.identity
		if not target.eligible or _history.get(identity, -1) == target.generation:
			continue
		for hurtbox in target.volumes:
			if Geometry.volumes_intersect(shape,hurtbox):
				_history[identity] = target.generation
				result.append({"event":"contact","attack_id":attack_id,"special":kind,"position":shape.a,"target_identity":target.identity,"target_generation":target.generation,"damage":moves[kind].damage,"impact":moves[kind].impact,"policy":"original_sandbox_move; inspiration only, not original game rules"})
				if kind == "tusk":
					projectile.active = false
				break
		if kind == "tusk" and not projectile.active:
			break
	if kind == "tusk" and projectile.expired:
		projectile.active = false
	return result

func snapshot() -> Dictionary:
	return {"kind":kind,"stage":stage,"age":age,"attack_id":attack_id,"origin":origin,"yaw":yaw,"volume":volume(),"mouth":mouth(),"projectile":projectile.duplicate(true),"landing_point":landing_point,"tracked_distance":_travel,"cancelled":cancelled,"airborne":airborne(),"name":"helicopter_slam" if kind == "slam" else kind}
