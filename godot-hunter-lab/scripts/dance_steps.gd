extends RefCounted

# Forefoot contacts in metres, looking along -Z. Each triplet reverses the lead.
const CONTACTS := [
	Vector3(-0.38, 0, 1.35), Vector3(-2.20, 0, 0), Vector3(-0.55, 0, -1.35),
	Vector3(0.38, 0, 1.35), Vector3(2.20, 0, 0), Vector3(0.55, 0, -1.35),
]
const WINDUP := [20, 14, 22]
const ACTIVE := [3, 3, 4]
const DURATION := [30, 24, 66]
const HALF := 120
const PERIOD := 2 * HALF
const RADIUS := [1.35, 1.65, 2.20]
const DAMAGE := [12, 16, 28]
const IMPACT := [15, 25, 45]

static func sample(tick: int) -> Dictionary:
	var local := tick % HALF
	var phase := 0
	while local >= DURATION[phase]:
		local -= DURATION[phase]
		phase += 1
	@warning_ignore("integer_division")
	var step := (tick / HALF) * 3 + phase
	var index := step % 6
	var right := index % 2 == 0
	var mark: Vector3 = CONTACTS[index]
	var planted: Vector3 = CONTACTS[index - 1]
	var air: int = WINDUP[phase]
	var hit: int = ACTIVE[phase]
	var stage := "windup"
	var progress := float(local) / air
	if local >= air + hit:
		stage = "recovery"
		progress = float(local - air - hit) / (DURATION[phase] - air - hit - 1)
	elif local >= air:
		stage = "active"
		progress = float(local - air) / (hit - 1)

	# Swing from the same foot's last mark. Never interpolate the stance foot.
	var swing := mark
	var lift := 0.0
	if local < air:
		var u := smoothstep(0.0, 1.0, progress)
		lift = 4.0 * u * (1.0 - u)
		swing = CONTACTS[index - 2].lerp(mark, u)
		swing.y = lift * (1.05 if phase == 2 else 0.74)
		swing.z += lift * [0.36, -0.36, 0.0][phase]
		swing.x += lift * (0.20 if right else -0.20)

	# Two light steps on the balls of the feet, then absorb the front step.
	var load := smoothstep(0.0, 7.0, float(local - air))
	var weight := lerpf(0.93, 0.07, load)
	var support_pitch := 0.0 if phase == 0 else 15.0 * (1.0 - load)
	var pitch := 15.0 * smoothstep(0.0, 0.45, float(local) / air) + 9.0 * lift
	var dip := 0.0
	if phase == 2:
		pitch *= 1.0 - load
		dip = 0.40 * load * (1.0 - smoothstep(10.0, 40.0, float(local - air)))
	return {
		"step_id": step, "beat": phase + 1, "foot": "right" if right else "left",
		"left": planted if right else swing, "right": swing if right else planted,
		"left_pitch": support_pitch if right else pitch, "right_pitch": pitch if right else support_pitch,
		"weight": weight if right else 1.0 - weight, "dip": dip,
		"center": mark, "radius": RADIUS[phase], "stage": stage, "progress": progress,
		"damage": DAMAGE[phase], "impact": IMPACT[phase],
	}
