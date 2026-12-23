extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const UpswingFX = preload("res://scripts/upswing_fx.gd")
const ChargeAudio = preload("res://scripts/charge_audio.gd")
const CENTER := Vector3(-1.25, 1.2, -2.0)
const TIP := Vector3(1.25, 0.75, -2.0)
const TINT := Color("ff8519")

class Rules extends Resource:
	var mote_count := 64
	var spark_count := 48
	var pull_acceleration := 8.0
	var tier_sound: AudioStream
	var tier_volume_db := 0.0
	var pitch_step := 0.15

var checks := 0
var failures: Array[String] = []
var samples := {}

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		print("ASSERT FAIL: ", message)

func run() -> void:
	var parent := Node3D.new()
	parent.position = Vector3(5, 2, -7)
	parent.rotation.y = 0.7
	root.add_child(parent)
	var fx := UpswingFX.new()
	parent.add_child(fx)
	_exercise(fx)
	if DisplayServer.get_name() != "headless" and failures.is_empty():
		await _render(fx)
	parent.free()
	var written := Results.write("upswing_fx_results.json", {
		"checks": checks, "failures": failures, "samples": samples,
	})
	quit(0 if written and failures.is_empty() else 1)

func _exercise(fx: UpswingFX) -> void:
	var rules := Rules.new()
	var motes := fx.get_node("Motes") as GPUParticles3D
	var sparks := fx.get_node("Sparks") as GPUParticles3D
	var chime := fx.get_node("TierChime") as AudioStreamPlayer3D
	check(fx.get_child_count() == 3 and not fx.visible and not motes.emitting
		and not sparks.emitting and not chime.playing, "two idle emitters and a silent 3D player")
	var pull := motes.process_material as ParticleProcessMaterial
	var spray := sparks.process_material as ParticleProcessMaterial
	check(not motes.local_coords and not sparks.local_coords
		and motes.draw_pass_1 is QuadMesh and sparks.draw_pass_1 is QuadMesh, "world-space quads")
	check(spray.direction.y > 0 and spray.initial_velocity_min > 0 and spray.gravity.y < 0,
		"upward sparks fall under gravity")

	var ratios: Array[float] = []
	var pitches: Array[float] = []
	for level in 4:
		var label := "level %d: " % level
		var center := CENTER + Vector3.RIGHT * level
		var tip := TIP + Vector3.FORWARD * level
		fx.advance(true, level, center, tip, TINT, rules)
		check(motes.emitting and sparks.emitting and motes.is_visible_in_tree() and sparks.is_visible_in_tree(),
			label + "both active while held")
		check(motes.global_position.is_equal_approx(center) and chime.global_position.is_equal_approx(center),
			label + "center independent of transformed parent")
		check(sparks.global_position.is_equal_approx(Vector3(tip.x, sparks.global_position.y, tip.z))
			and sparks.global_position.y > 0.015 and sparks.global_position.y < 0.10, label + "ground under tip")
		check(motes.amount == rules.mote_count and sparks.amount == rules.spark_count
			and sparks.amount_ratio > (ratios.back() if level else 0.0), label + "increasing spark density")
		ratios.append(sparks.amount_ratio)
		check(not chime.playing, label + "advance never plays a cue")
		if level > 0:
			fx.tier(level, rules)
			check(chime.playing and chime.stream == ChargeAudio.chime_clip(1)
				and is_equal_approx(chime.pitch_scale, 1.0 + (level - 1) * rules.pitch_step),
				label + "single cached timbre pitched at the edge")
			pitches.append(chime.pitch_scale)
			chime.stop()
	samples["spark_ratios"] = ratios
	samples["pitches"] = pitches
	check(sparks.amount_ratio == 1.0 and pull.color == TINT and spray.color == TINT, "full budget and tint")
	check(pull.emission_shape == ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
		and pull.emission_sphere_radius > 0 and pull.gravity == Vector3.ZERO and pull.initial_velocity_max == 0
		and pull.radial_accel_min == -rules.pull_acceleration and pull.radial_accel_max == -rules.pull_acceleration,
		"stationary shell accelerates inward")

	rules.mote_count = 31
	rules.spark_count = 20
	rules.pull_acceleration = 12.0
	rules.tier_sound = ChargeAudio.chime_clip(3)
	rules.tier_volume_db = -6.0
	rules.pitch_step = 0.25
	fx.advance(true, 2, CENTER, TIP, Color.RED, rules)
	check(motes.amount == 31 and sparks.amount == 20 and pull.radial_accel_max == -12.0
		and pull.color == Color.RED and spray.color == Color.RED, "live count, pull and tint")
	fx.tier(0, rules)
	check(not chime.playing, "no tier zero cue")
	fx.tier(2, rules)
	check(chime.playing and chime.stream == rules.tier_sound and chime.pitch_scale == 1.25
		and chime.volume_db == -6.0, "custom stream and playback controls")
	fx.advance(false, 0, CENTER, TIP, TINT, rules)
	check(not fx.visible and not motes.emitting and not sparks.emitting and chime.playing,
		"release stops particles but lets the cue finish")
	fx.advance(true, 1, CENTER, TIP, TINT, rules)
	check(motes.emitting and sparks.emitting and motes.process_material == pull
		and sparks.process_material == spray and fx.get_child_count() == 3, "reuse after release, no aura")
	fx.clear()
	fx.clear()
	check(not fx.visible and not motes.emitting and not sparks.emitting and not chime.playing, "hard clear")
	rules.spark_count = 0
	fx.advance(true, 0, CENTER, TIP, TINT, rules)
	check(motes.emitting and not sparks.emitting and not sparks.is_visible_in_tree(), "zero spark budget")
	fx.clear()

func _render(fx: UpswingFX) -> void:
	var camera := Camera3D.new()
	camera.position = Vector3(0, 1.0, 3.0)
	camera.fov = 40.0
	root.add_child(camera)
	var sparks := fx.get_node("Sparks") as GPUParticles3D
	sparks.use_fixed_seed = true
	sparks.seed = 214
	var low := await _lit_pixels(fx, 0)
	fx.clear()
	var high := await _lit_pixels(fx, 3)
	samples["lit_pixels_0"] = low
	samples["lit_pixels_3"] = high
	check(low[0] > 20 and low[1] > 20 and high[0] > 20, "both emitters render above background")
	check(high[1] > low[1], "full tier shows more sparks than tier zero")
	fx.clear()
	camera.free()

func _lit_pixels(fx: UpswingFX, level: int) -> Array:
	# The camera sees only motes on the left and only sparks on the right.
	var rules := Rules.new()
	for frame in 45:
		fx.advance(true, level, CENTER, TIP, TINT, rules)
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var pixels := [0, 0]
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x, y).r > 0.4:
				pixels[int(x >= image.get_width() * 0.5)] += 1
	return pixels
