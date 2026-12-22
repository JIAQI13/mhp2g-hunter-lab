extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const Controller = preload("res://scripts/hunter_controller.gd")
const AUDIO := "res://scripts/charge_audio.gd"

# Record playback requests without depending on an audio device or a mixer clock.
class MeterProbe extends "res://scripts/charge_meter.gd":
	var starts: Array[AudioStream] = []
	var voices := {}

	func _set_playing(player: AudioStreamPlayer, active: bool) -> void:
		if active:
			starts.append(player.stream)
			voices[player] = player.stream
		else:
			voices.erase(player)

var checks := 0
var failures: Array[String] = []
var edges: Array[int] = []
var full := 0
var clips := {}

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		print("ASSERT FAIL: ", message)

func run() -> void:
	var meter := MeterProbe.new()
	root.add_child(meter)
	var audio = load(AUDIO) if ResourceLoader.exists(AUDIO) else null
	check(meter.chime.stream != null and meter.chime.stream.get_length() > 0.2, "legacy full cue on ready")
	check(meter.has_signal("tier_up"), "tier_up signal")
	check(meter.has_method("silence"), "silence for session reset")
	check(meter.get("hum") is AudioStreamPlayer, "independent hum player")
	check(audio != null and audio.can_instantiate(), "offline charge WAV bank")
	if failures.is_empty():
		_exercise(meter, audio)
	meter.free()
	if audio != null:
		_measure_bank(audio)
	var written := Results.write("charge_audio_results.json", {
		"checks": checks, "failures": failures, "edges": edges, "filled": full, "clips": clips,
	})
	quit(0 if written and failures.is_empty() else 1)

func _exercise(meter, audio) -> void:
	var controller := Controller.new()
	controller.reset()
	var state := controller.state
	state.cate = 1
	state.sub = 19
	state.phase = 2
	state.held = Controller.TRIANGLE
	meter.tier_up.connect(func(tier: int):
		edges.append(tier)
		check(meter.level == tier and meter.chime.stream == audio.chime_clip(tier)
			and meter.hum.stream == audio.hum_clip(tier), "sound and meter on edge %d" % tier))
	meter.filled.connect(func(): full += 1)
	meter.sample(controller)
	check(not meter.visible and meter.starts.is_empty(), "no sound before live count")
	var expected := [audio.hum_clip(0)]
	for count in [1, 29, 30, 31, 59, 60, 79, 80, 85]:
		state.charge = count
		meter.sample(controller)
		meter.sample(controller)
		var tier := 0 if count < 30 else 1 if count < 60 else 2 if count < 80 else 3
		if count in [30, 60, 80]:
			expected.append(audio.hum_clip(tier))
			expected.append(audio.chime_clip(tier))
		check(meter.visible and meter.level == tier and meter.progress == mini(count, 80), "meter at %d" % count)
		check(meter.starts == expected, "no loop restart or extra one-shot at %d" % count)
	check(edges == [1, 2, 3] and full == 1 and state.level == 0, "three edges, single full, no controller writes")
	controller.focus_d8 = true
	meter.sample(controller)
	check(meter.level == 2 and meter.hum.stream == audio.hum_clip(2), "hum follows a mid-hold skill change")
	controller.focus_d8 = false
	meter.sample(controller)
	expected.append_array([audio.hum_clip(2), audio.hum_clip(3)])
	check(meter.starts == expected and edges == [1, 2, 3] and full == 1, "returning to full does not replay")
	state.held = 0
	meter.sample(controller)
	meter.sample(controller)
	check(not meter.visible and meter.level == 0 and meter.progress == 0, "release clears meter")
	check(not meter.voices.has(meter.hum) and meter.voices.get(meter.chime) == audio.chime_clip(3),
		"release stops only hum")

	state.held = Controller.TRIANGLE
	controller.focus_d7 = true
	for count in [23, 24, 48, 63, 64]:
		state.charge = count
		meter.sample(controller)
		var tier := 0 if count < 24 else 1 if count < 48 else 2 if count < 64 else 3
		check(meter.level == tier and meter.progress == int(count * 1.25), "focus at %d" % count)
	check(edges == [1, 2, 3, 1, 2, 3] and full == 2, "rearmed on next windup")
	state.aux = 1
	meter.sample(controller)
	check(not meter.voices.has(meter.hum) and not meter.visible and meter.voices.has(meter.chime),
		"auto release with button held")
	state.aux = 0
	controller.focus_d7 = false
	controller.focus_d8 = true
	state.charge = 95
	meter.sample(controller)
	check(meter.level == 2 and full == 2, "slow charge just before full")
	state.cate = 0
	meter.sample(controller)
	check(not meter.voices.has(meter.hum) and not meter.visible, "interruption stops loop")
	state.cate = 1
	state.charge = 96
	meter.sample(controller)
	check(meter.voices.size() == 2 and full == 3, "both voices on full edge")
	meter.silence()
	meter.silence()
	check(not meter.visible and meter.voices.is_empty(), "session reset stops both")

func _measure_bank(audio) -> void:
	for kind in ["hum", "chime"]:
		var loop: bool = kind == "hum"
		var previous := 0.0
		for tier in range(0 if loop else 1, 4):
			var label := "%s_%d" % [kind, tier]
			var wav: AudioStreamWAV = audio.hum_clip(tier) if loop else audio.chime_clip(tier)
			var data := wav.data
			var frames := data.size() >> 1
			check(wav.format == AudioStreamWAV.FORMAT_16_BITS and not wav.stereo and wav.mix_rate == 48000,
				label + " mono PCM16/48k")
			check(frames > 0 and data.size() == frames * 2, label + " whole samples")
			if frames == 0:
				continue
			var crossings := 0
			var peak := 0
			var late_peak := 0
			var last := 0
			for i in frames:
				var x := data.decode_s16(i * 2)
				if last <= 0 and x > 0:
					crossings += 1
				last = x
				peak = maxi(peak, absi(x))
				if i > frames * 0.75:
					late_peak = maxi(late_peak, absi(x))
			var hz := crossings / wav.get_length()
			clips[label] = {"hz": hz, "peak": peak, "seconds": wav.get_length()}
			check(hz > previous and peak > 500 and peak < 30000, label + " rising pitch, audible, unclipped")
			previous = hz
			check(data.decode_s16(0) == 0, label + " starts at zero")
			if loop:
				check(wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and wav.loop_begin == 0
					and wav.loop_end == frames and absi(last) < 128, label + " seamless loop")
				check(hz >= 40 and hz < 150 and late_peak > peak * 0.5, label + " sustained bass")
			else:
				check(wav.loop_mode == AudioStreamWAV.LOOP_DISABLED and wav.get_length() < 0.32,
					label + " short one-shot")
				check(hz > 300 and late_peak < peak * 0.1 and last == 0, label + " decaying ring")
