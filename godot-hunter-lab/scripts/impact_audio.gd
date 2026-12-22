extends Node

const RATE := 48000
const THUD_START := roundi(0.022 * RATE)

# A play request can arrive before warmup finishes. Only wait for that clip.
class Clip:
	var lock := Mutex.new()
	var wav: AudioStreamWAV

	func read(build: Callable, heavy: bool) -> AudioStreamWAV:
		lock.lock()
		if not wav:
			wav = build.call(heavy)
		lock.unlock()
		return wav

static var _swings: Array[Clip] = [Clip.new(), Clip.new()]
static var _hits: Array[Clip] = [Clip.new(), Clip.new()]
static var _clash := Clip.new()

var _blade: AudioStreamPlayer
var _contact: AudioStreamPlayer
var _warmup: Thread

func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		return
	_blade = AudioStreamPlayer.new()
	_contact = AudioStreamPlayer.new()
	add_child(_blade)
	add_child(_contact)
	prewarm()

func prewarm() -> void:
	if not _warmup and is_inside_tree():
		_warmup = Thread.new()
		_warmup.start(_build_bank, Thread.PRIORITY_LOW)

static func _build_bank() -> void:
	for strength in [0.0, 1.0]:
		swing_clip(strength)
		hit_clip(strength)
	clash_clip()

func _exit_tree() -> void:
	if _warmup and _warmup.is_started():
		_warmup.wait_to_finish()
	_warmup = null

func swing(strength: float) -> void:
	if _blade:
		_blade.stream = swing_clip(strength)
		_blade.play()

func hit(strength: float) -> void:
	if _contact:
		_contact.stream = hit_clip(strength)
		_contact.play()

func clash() -> void:
	if _contact:
		_contact.stream = clash_clip()
		_contact.play()

func clear() -> void:
	if _blade:
		_blade.stop()
		_contact.stop()

## Shared read-only one-shots for offline mixing. No node or player required.
## Both tiers include their final gain; align sample zero to the event.
static func swing_clip(strength: float) -> AudioStreamWAV:
	var heavy := clampf(strength, 0.0, 1.0) >= 0.5
	return _swings[int(heavy)].read(_make_swing, heavy)

static func hit_clip(strength: float) -> AudioStreamWAV:
	var heavy := clampf(strength, 0.0, 1.0) >= 0.5
	return _hits[int(heavy)].read(_make_hit, heavy)

static func clash_clip() -> AudioStreamWAV:
	return _clash.read(_make_hit.bind(true), true)

static func _make_swing(heavy: bool) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8741 if heavy else 2603
	var pcm := PackedFloat32Array()
	pcm.resize(roundi(RATE * (0.31 if heavy else 0.235)))
	var low := 0.0
	var band := 0.0
	var air := 0.0
	var body := 0.0
	for i in pcm.size():
		var u := float(i) / pcm.size()
		var distance := (u - 0.31) / (0.17 if u < 0.31 else 0.27)
		var rush := exp(-distance * distance) * smoothstep(0.0, 0.14, u)
		var noise := rng.randf_range(-1.0, 1.0)
		# Moving blade resonance drops past the listener; a wider wake trails it.
		var hz := (1450.0 - 1080.0 * smoothstep(0.12, 0.70, u)) * (0.72 if heavy else 1.0)
		var f := TAU * hz / RATE
		low += f * band
		band += f * (noise - low - 0.63 * band)
		air += 0.49 * (noise - air)
		body += 0.024 * (noise - body)
		pcm[i] = rush * (band + 0.24 * air) + sqrt(rush) * body * (2.4 if heavy else 1.5)
	return _encode(pcm, 0.28 if heavy else 0.19)

static func _make_hit(heavy: bool, metal := false) -> AudioStreamWAV:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6719 if heavy else 3953
	var pcm := PackedFloat32Array()
	pcm.resize(roundi(RATE * (0.56 if heavy else 0.42)))
	var pitch := 0.84 if heavy else 1.0
	var edge := 0.0
	var grain := 0.0
	var rumble := 0.0
	for i in pcm.size():
		var t := float(i) / RATE
		var noise := rng.randf_range(-1.0, 1.0)
		edge += 0.64 * (noise - edge)
		grain += 0.13 * (edge - grain)
		rumble += 0.035 * (grain - rumble)
		# Two close tears, then the steel's inharmonic modes die at different rates.
		var tear := exp(-104.0 * t) + 0.46 * exp(-460.0 * absf(t - 0.009))
		var angle := TAU * t * pitch
		var ring := 0.095 * sin(2173.0 * angle) * exp(-47.0 * t)
		ring += 0.055 * sin(1271.0 * angle) * exp(-19.0 * t)
		ring += 0.032 * sin(526.0 * angle) * exp(-10.0 * t)
		if metal:
			ring += 0.26 * sin(1850.0 * angle) * exp(-9.0 * t)
			ring += 0.17 * sin(3044.0 * angle) * exp(-13.0 * t)
			ring += 0.09 * sin(4251.0 * angle) * exp(-22.0 * t)
		var sample := smoothstep(0.0, 0.0007, t) * ((edge - grain) * tear + ring)
		# Diffuse residual energy, band-limited to leave space for the low hit.
		sample += 0.23 * (grain - rumble) * smoothstep(0.008, 0.05, t) * exp(-9.0 * t)
		if i >= THUD_START:
			# Integrate a falling pitch. Keep the thud sample-locked to the cut.
			var age := float(i - THUD_START) / RATE
			var phase := TAU * ((57.0 if heavy else 81.0) * age + 1.45 * (1.0 - exp(-48.0 * age)))
			var decay := exp(-(15.0 if heavy else 19.0) * age)
			var weight := sin(phase) + 0.32 * sin(1.93 * phase) * decay
			var crunch := (2.8 * rumble + 0.56 * grain) * exp(-26.0 * age)
			sample += smoothstep(0.0, 0.002, age) * (0.86 * weight * decay + crunch)
		pcm[i] = sample
	return _encode(pcm, 0.63 if heavy else 0.44)

# Remove DC, taper the tail and scale the finished mix once, without clipping.
# Even coincident peaks of the two independent voices sum to at most 0.91.
static func _encode(pcm: PackedFloat32Array, target: float) -> AudioStreamWAV:
	var dc := 0.0
	var peak := 0.0
	for i in pcm.size():
		dc += 0.002 * (pcm[i] - dc)
		pcm[i] = (pcm[i] - dc) * smoothstep(0.0, 0.03 * RATE, pcm.size() - 1 - i)
		peak = maxf(peak, absf(pcm[i]))
	var bytes := PackedByteArray()
	bytes.resize(2 * pcm.size())
	var gain := target * 32767.0 / peak
	for i in pcm.size():
		bytes.encode_s16(2 * i, roundi(pcm[i] * gain))
	var wav := AudioStreamWAV.new()
	wav.mix_rate = RATE
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = false
	wav.data = bytes
	return wav
