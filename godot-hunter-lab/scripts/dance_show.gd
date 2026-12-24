extends RefCounted

const Basic := preload("res://scripts/dance_steps.gd")
const MODES := ["show", "moon", "side", "spin", "basic"]
const TITLES := {"show":"三式连战", "moon":"月影倒行", "side":"折光侧滑", "spin":"双轮回旋", "basic":"交替三步"}
const BEATS := {"moon":5, "side":4, "spin":3, "basic":3}
const LENGTH := 180
const LEFT := Vector3(-0.82, 0, -1.28)
const RIGHT := Vector3(0.82, 0, -1.28)

static func sample(tick: int, mode := "show") -> Dictionary:
	if mode == "basic":
		var basic := Basic.sample(tick)
		basic.move = mode
		basic.tick = tick
		return basic
	@warning_ignore("integer_division")
	var phrase := tick / LENGTH
	var move: String = MODES[1 + phrase % 3] if mode == "show" else mode
	# Leave room for up to five distinct contacts per phrase, even in practice.
	var p := {"move":move, "tick":tick, "step_id":phrase * 5, "left":LEFT, "right":RIGHT,
		"left_pitch":0.0, "right_pitch":0.0, "weight":0.5, "dip":0.0,
		"yaw":0.0, "left_yaw":0.0, "right_yaw":0.0, "shape":"disk", "punish":false}
	var t := tick % LENGTH
	match move:
		"moon": _moon(p,t)
		"side": _side(p,t)
		"spin": _spin(p,t)
	return p

static func _beat(p: Dictionary, index: int, local: int, windup: int, hit: int,
		length: int, damage: int, power: int, cue: String) -> void:
	p.step_id += index
	p.beat = index + 1
	p.damage = damage
	p.impact = power
	p.cue = cue
	if local < windup:
		p.stage = "windup"
		p.progress = float(local) / windup
	elif local < windup + hit:
		p.stage = "active"
		p.progress = float(local - windup) / (hit - 1)
	else:
		p.stage = "recovery"
		p.progress = float(local - windup - hit) / (length - windup - hit - 1)

static func _arc(u: float) -> float:
	return 4.0 * u * (1.0 - u)

static func _moon(p: Dictionary, t: int) -> void:
	const STRIDE := 1.02
	if t < 96:
		@warning_ignore("integer_division")
		var i := t / 24
		var n := t % 24
		var right := i % 2 == 0
		var slider := "right" if right else "left"
		var support := "left" if right else "right"
		var base := RIGHT if right else LEFT
		var point := base + Vector3.BACK * ((i + 1) * STRIDE)
		# Switch heels only while both pads are still. The light flat foot
		# catches up, then passes the ball of the loaded foot.
		var load := smoothstep(0, 5, n)
		var glide := smoothstep(5, 18, n)
		p[support] += Vector3.BACK * (i * STRIDE)
		p[slider] = (base + Vector3.BACK * (maxi(0,i - 1) * STRIDE)).lerp(point,glide)
		p[slider + "_pitch"] = 0.0 if i == 0 else 24.0 * (1.0 - load)
		p[support + "_pitch"] = 24.0 * load
		p.weight = lerpf(0.5 if i == 0 else (0.10 if right else 0.90), 0.90 if right else 0.10, load)
		p.dip = 0.19 * _arc(load) + 0.09 * _arc(glide)
		p.foot = slider
		p.shape = "lane"
		p.center = Vector3(base.x,0,-4.5)
		p.lane_end = point
		p.radius = 0.96
		_beat(p,i,n,19,3,24,12,14,"横移离开光轨")
		return

	# Break the backslide with a long reaching step, then gather the back foot.
	_beat(p,4,t-96,32,5,84,30,44,"避开回冲")
	p.foot = "left"
	p.center = LEFT
	p.radius = 2.20
	var reach := smoothstep(100,128,t)
	var gather := smoothstep(134,156,t)
	var settle := smoothstep(157,177,t)
	p.left = LEFT + Vector3.BACK * (4*STRIDE*(1.0-reach)) + Vector3.UP * (1.48*_arc(reach))
	p.right = RIGHT + Vector3.BACK * (3*STRIDE*(1.0-gather)) + Vector3.UP * (0.42*_arc(gather))
	p.left_pitch = 23.0 * _arc(reach)
	p.right_pitch = 24.0 * (1.0-smoothstep(126,134,t)) + 15.0*_arc(gather)
	p.weight = 0.1 + 0.8*smoothstep(127,134,t) - 0.4*settle
	p.dip = 0.43 * smoothstep(126,132,t) * (1.0-settle)
	p.punish = p.stage == "recovery"

static func _side(p: Dictionary, t: int) -> void:
	const WAYPOINTS := [0.0, 2.0, 0.0, -2.0, 0.0]
	@warning_ignore("integer_division")
	var i := mini(t / 36,3)
	var n := t - i*36
	var start: float = WAYPOINTS[i]
	var finish: float = WAYPOINTS[i+1]
	var sign_x := signf(finish-start)
	var right := sign_x > 0
	var lead := "right" if right else "left"
	var trail := "left" if right else "right"
	# Open the toes, sweep on a shallow arc, then reel in the trailing foot.
	var open := smoothstep(0,7,n)
	var sweep := smoothstep(8,24,n)
	var pull := smoothstep(25,35,n)
	var transfer := smoothstep(16,25,n)
	var close := smoothstep(29,35,n)
	p[lead] += Vector3.RIGHT * lerpf(start,finish,sweep) + Vector3.FORWARD * (0.96*_arc(sweep))
	p[trail] += Vector3.RIGHT * lerpf(start,finish,pull)
	p[lead+"_yaw"] = -sign_x * 0.32 * (open - close)
	p[trail+"_yaw"] = sign_x * 0.13 * (open - transfer)
	p[lead+"_pitch"] = 21.0*(transfer-close)
	p[trail+"_pitch"] = 21.0*(open-transfer)
	p.weight = 0.5 + sign_x*0.38*(open-2.0*transfer+close)
	# Stay low across the transfer instead of straightening between the arcs.
	p.dip = 0.29*_arc(sweep) + 0.16*_arc(transfer) + 0.14*_arc(pull)
	p.foot = lead
	p.center = p[lead]
	p.radius = 1.58
	_beat(p,i,n,12,13,36 if i < 3 else 72,16,23,"前后错开横扫")
	p.punish = t >= 144
	if p.punish:
		p.dip = 0.26 * _arc(float(t-144)/35)

static func _spin(p: Dictionary, t: int) -> void:
	# Two revolutions, with the second faster. Pull in the free knee between
	# arcs; the support pad stays fixed in stage space throughout the turn.
	var turn := smoothstep(6,56,t) + smoothstep(56,100,t)
	var extend := _arc(turn - floorf(turn))
	var balance := smoothstep(0,9,t) - smoothstep(123,132,t)
	var lift := smoothstep(5,16,t) - smoothstep(104,128,t)
	p.yaw = TAU * turn
	p.left = RIGHT + Basis(Vector3.UP,p.yaw) * (LEFT - RIGHT +
		Vector3(-1.45*extend, 1.48*lift - 0.91*extend, -0.50*extend))
	p.right_pitch = 24.0 * balance
	p.left_pitch = 25.0 * lift
	p.weight = 0.50 - 0.43*balance + 0.32*(smoothstep(128,136,t)-smoothstep(151,175,t))
	p.dip = 0.22 * extend + 0.46 * (smoothstep(125,133,t)-smoothstep(145,175,t))
	p.foot = "left"
	p.center = RIGHT
	if t < 100:
		p.shape = "ring"
		p.radius = 5.20
		p.inner = 1.70
		if t < 56:
			_beat(p,0,t,28,10,56,18,24,"进内圈躲外环")
		else:
			_beat(p,1,t-56,20,10,44,20,25,"留在内圈")
	else:
		_beat(p,2,t-100,28,5,80,32,46,"离开圆心")
		p.radius = 2.55
		p.punish = p.stage == "recovery"
