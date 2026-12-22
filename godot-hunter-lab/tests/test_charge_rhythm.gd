extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const Controller = preload("res://scripts/hunter_controller.gd")
const Animator = preload("res://scripts/hunter_animator.gd")
const J := Controller.TRIANGLE
const ROLL := Controller.CROSS
var c := Controller.new()
var checks := 0
var failures: Array[String] = []
var counts := {}

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)

func step(held := 0) -> Dictionary:
	return c.tick(held, 0, 0)

func start(modern := true) -> void:
	c.reset()
	c.rhythm.enabled = modern
	c.toggle_weapon()
	for i in 75:
		step()

func windup(count: int) -> int:
	var n := 0
	for i in 200:
		var s := step(J)
		if s.charge > 0 and s.cate == 1 and s.sub in Controller.CHARGE:
			n += 1
			if s.charge >= count:
				return n
	check(false, "could not reach %d" % count)
	return -1

func release(held := 0) -> int:
	for i in 45:
		for e in step(held).events:
			if e.event == "attack_spawn":
				return e.attack_scale
	return -1

func timing() -> void:
	for row in [[79,130], [80,156], [85,156], [86,130]]:
		start()
		windup(row[0])
		var scale := release()
		check(scale == row[1], "physical release at %d got scale %d" % [row[0], scale])
		check(c.rhythm.bonus_ready == (scale == 156), "reward on perfect edge only")
	start()
	windup(80)
	check(release(J) == 130 and not c.rhythm.bonus_ready, "auto-release is never perfect")
	start(false)
	windup(80)
	check(release() == 130 and not c.rhythm.bonus_ready, "classic untouched")
	for full in [80, 64, 96]:
		c.focus_d7 = full == 64
		c.focus_d8 = full == 96
		start()
		check(windup(full) == full, "first charge %d" % full)
		check(release() == 156, "perfect %d" % full)
		for i in 110:
			step()
		var accelerated := windup(full)
		counts[str(full)] = accelerated
		check(accelerated == ceili(full * 0.7) and not c.rhythm.bonus_ready, "shorter by 30 percent: %d" % accelerated)
		check(release(J) == 130, "accelerated auto-release")
		for i in 110:
			step()
		check(windup(full) == full, "bonus spent once")
	c.focus_d8 = false

func tackle() -> void:
	start()
	windup(35)
	var origin: Vector3 = c.state.position
	var energy: int = c.state.stamina
	var s := step(J | ROLL)
	check(c.rhythm.armored and s.stamina == energy - 75, "cost and armor on entry")
	check(c.queue_incoming(20, 40, 0).status == "pending", "contact still queues")
	check(c.queue_incoming(20, 40, 0).get("duplicate", false), "one incoming")
	for i in 11:
		s = step(J | ROLL)
		check(c.rhythm.armored and s.hp == 92 and not c.is_recovering(), "contact retained, no stagger %d" % i)
	check(absf(s.position.z - origin.z - 55.0) < 0.1, "bounded shoulder travel")
	c.queue_incoming(10, 40, 0)
	s = step(J)
	check(not c.rhythm.armored and s.hp == 88 and not c.is_recovering(), "last contact uses queued armor")
	check(c.charge_level(s.charge) == 2, "tackle skips one charge tier")
	step(J | ROLL)
	check(not c.rhythm.armored, "one tackle per charge")
	c.queue_incoming(20, 40, 0)
	step(J)
	check(c.state.hp == 68 and c.is_recovering(), "no immunity after tackle")
	start()
	windup(60)
	step(J | ROLL)
	check(release() == 130 and not c.rhythm.bonus_ready, "release buffered during tackle cannot earn perfect")
	start()
	windup(10)
	step(J | ROLL)
	c.queue_incoming(255, 40, 0)
	step(J)
	check(c.is_dead() and not c.rhythm.armored, "armor cannot prevent death")
	start()
	windup(10)
	c.state.stamina = 20
	step(J | ROLL)
	check(not c.rhythm.armored, "requires stamina")
	start(false)
	windup(10)
	step(J | ROLL)
	check(not c.rhythm.armored, "classic has no tackle")

func riposte() -> void:
	for wait in [0, 29, 30, 32]:
		start()
		step(J | Controller.CIRCLE)
		for i in 38:
			step()
		c.grant_offset()
		for i in wait:
			step()
		var s := step(J)
		var full: bool = s.events.any(func(e): return e.event == "attack_spawn" and e.record == 93)
		check(full == (wait < 30), "riposte needs fresh press inside window %d" % wait)
		check(not c.rhythm.bonus_ready and c.rhythm.riposte_left == 0, "riposte not chainable")

func _initialize() -> void:
	var animator := Animator.new()
	check(animator.load_data(), "load")
	c.configure(animator)
	check(c.get("rhythm") != null, "rhythm extension installed")
	if c.get("rhythm") != null:
		timing()
		tackle()
		riposte()
	var written := Results.write("charge_rhythm_results.json", {"checks":checks, "failures":failures, "accelerated":counts})
	quit(0 if written and failures.is_empty() else 1)
