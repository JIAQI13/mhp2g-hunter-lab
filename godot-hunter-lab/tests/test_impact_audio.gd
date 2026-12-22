extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const SCRIPT := "res://scripts/impact_audio.gd"
const MS := 48 # Samples per millisecond, independent of the synthesis code.

var checks := 0
var failures: Array[String] = []
var clips := {}
var warmup_ms := 0.0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		print("ASSERT FAIL: ", message)

func run() -> void:
	var audio = load(SCRIPT) if ResourceLoader.exists(SCRIPT) else null
	check(audio != null and audio.can_instantiate(), "load impact audio")
	if failures.is_empty():
		await _exercise(audio)
	var written := Results.write("impact_audio_results.json", {
		"engine": Engine.get_version_info().string, "checks": checks, "failures": failures, "clips": clips,
		"warmup_ms": warmup_ms,
	})
	quit(0 if written and failures.is_empty() else 1)

func _exercise(audio) -> void:
	var buses := AudioServer.bus_count
	var volume := AudioServer.get_bus_volume_db(0)
	var node = audio.new()
	root.add_child(node)
	node.clear()
	for strength in [-1.0, 0.0, 0.49, 0.5, 1.0, 2.0]:
		node.swing(strength)
		node.hit(strength)
	await process_frame
	if DisplayServer.get_name() == "headless":
		check(node.find_children("*", "AudioStreamPlayer", true, false).is_empty(), "no headless players")
		check(node._warmup == null, "no automatic headless warmup")
	node.clear()
	node.clear()
	# Exercise the live warmup explicitly, including unloading while it runs.
	var started := Time.get_ticks_usec()
	node.prewarm()
	check(node._warmup.is_started(), "background synthesis started")
	node.free()
	warmup_ms = (Time.get_ticks_usec() - started) / 1000.0
	check(AudioServer.bus_count == buses and AudioServer.get_bus_volume_db(0) == volume, "bus unchanged")

	# Video rendering must work without a live node or an audio device.
	for kind in ["swing", "hit"]:
		var get_clip := Callable(audio, kind + "_clip")
		var light: AudioStreamWAV = get_clip.call(0.0)
		var heavy: AudioStreamWAV = get_clip.call(1.0)
		check(light != null and heavy != null and light != heavy, kind + " two clips")
		check(get_clip.call(-1.0) == light and get_clip.call(0.49) == light, kind + " light cache")
		check(get_clip.call(2.0) == heavy and get_clip.call(0.5) == heavy, kind + " heavy cache")
		_measure(kind + "_light", light, kind == "hit")
		_measure(kind + "_heavy", heavy, kind == "hit")
		if not failures.is_empty():
			return
		var a: Dictionary = clips[kind + "_light"]
		var b: Dictionary = clips[kind + "_heavy"]
		check(b.rms > a.rms * 1.1 and b.duration_ms > a.duration_ms, kind + " heavier and longer")
		check(b.peak > a.peak, kind + " stronger peak")
	check(clips.swing_heavy.peak + clips.hit_heavy.peak < 0.95, "headroom at any swing/hit offset")

func _measure(label: String, wav: AudioStreamWAV, hit: bool) -> void:
	if wav == null:
		return
	var bytes := wav.data
	check(wav.format == AudioStreamWAV.FORMAT_16_BITS and not wav.stereo and wav.mix_rate == 48000,
		label + " mono PCM16/48k")
	check(wav.loop_mode == AudioStreamWAV.LOOP_DISABLED and bytes.size() % 2 == 0, label + " one shot")
	var samples := PackedFloat32Array()
	samples.resize(bytes.size() >> 1)
	var duration := samples.size() / float(MS)
	check(duration >= (350 if hit else 180) and duration <= 800, label + " duration")
	if not failures.is_empty():
		return
	var peak := 0.0
	var sum_samples := 0.0
	for i in samples.size():
		var x := bytes.decode_s16(i * 2) / 32768.0
		samples[i] = x
		peak = maxf(peak, absf(x))
		sum_samples += x
	var dc := sum_samples / samples.size()
	var rms := _rms(samples, 0, int(duration))
	var stats := {"duration_ms": duration, "peak": peak, "rms": rms, "dc": dc}
	clips[label] = stats
	check(peak > 0.1 and peak < 0.8 and rms > 0.01, label + " audible, no clipping")
	check(absf(dc) < 0.002, label + " low DC")
	check(samples[0] == 0.0 and samples[-1] == 0.0, label + " zero endpoints")
	check(_rms(samples, int(duration) - 5, int(duration)) < 0.001, label + " fades to silence")
	if hit:
		stats.bass_onset_ms = _bass_onset_ms(samples)
		stats.tail_rms = _rms(samples, 180, 260)
		stats.tail_difference_rms = _rms(samples, 180, 260, true)
		var body := _rms(samples, 25, 75)
		check(_rms(samples, 0, 4) > 0.025, label + " immediate cut")
		check(_rms(samples, 0, 12, true) > 2.0 * _rms(samples, 40, 70, true), label + " bright attack")
		check(stats.bass_onset_ms >= 20 and stats.bass_onset_ms <= 25, label + " delayed bass")
		check(body > 0.04 and stats.tail_rms > 0.002 and stats.tail_rms < body * 0.4, label + " decaying ring")
		check(stats.tail_difference_rms > stats.tail_rms * 0.015, label + " overtones in the tail")
	else:
		var rush := _rms(samples, 55, 105)
		check(rush > 2.0 * _rms(samples, 0, 12), label + " swells")
		check(rush > 2.0 * _rms(samples, int(duration) - 45, int(duration)), label + " recedes")

func _rms(samples: PackedFloat32Array, start_ms: int, end_ms: int, difference := false) -> float:
	var energy := 0.0
	for i in range(start_ms * MS, end_ms * MS):
		var x := samples[i]
		if difference and i > 0:
			x -= samples[i - 1]
		energy += x * x
	return sqrt(energy / ((end_ms - start_ms) * MS))

# A centered 3 ms boxcar rejects the cutting noise without adding filter latency.
func _bass_onset_ms(samples: PackedFloat32Array) -> float:
	const WIDTH := 3 * MS
	var low := PackedFloat32Array()
	var total := 0.0
	var peak := 0.0
	for i in 60 * MS:
		total += samples[i]
		if i >= WIDTH:
			total -= samples[i - WIDTH]
		if i >= WIDTH - 1:
			low.append(absf(total / WIDTH))
			peak = maxf(peak, low[-1])
	var threshold := peak * 0.25
	for i in low.size():
		if low[i] > threshold:
			return (i + WIDTH * 0.5) / MS
	return -1.0
