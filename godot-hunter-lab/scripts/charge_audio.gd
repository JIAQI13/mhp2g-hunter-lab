extends RefCounted

const RATE := 48000

# Precompute once, never synthesize on a simulation tick.
static var _chimes: Array[AudioStreamWAV] = [
	_make_chime(440.0, 0.14), _make_chime(660.0, 0.18), _make_chime(880.0, 0.24),
]
static var _hums: Array[AudioStreamWAV] = [
	_make_hum(56.0, 0.032), _make_hum(68.0, 0.043),
	_make_hum(84.0, 0.055), _make_hum(108.0, 0.068),
]

## Shared read-only mono PCM16 clips, including gain, for live and offline use.
static func chime_clip(tier: int) -> AudioStreamWAV:
	return _chimes[clampi(tier, 1, 3) - 1]

## Tier zero starts on the first live count, before the first chime.
static func hum_clip(tier: int) -> AudioStreamWAV:
	return _hums[clampi(tier, 0, 3)]

static func _make_chime(hz: float, duration: float) -> AudioStreamWAV:
	var frames := roundi(RATE * duration)
	var pcm := PackedByteArray()
	pcm.resize(2 * frames)
	for i in frames:
		var t := float(i) / RATE
		var phase := TAU * hz * t
		# A short, low knock under the ringing fifth of the original full cue.
		var knock := 0.45 * sin(TAU * 145.0 * t) * exp(-95.0 * t)
		var ring := (sin(phase) + 0.45 * sin(1.5 * phase)) * exp(-5.3 * t / duration)
		var envelope := smoothstep(0.0, 0.002, t) * smoothstep(0.0, 0.012, duration - t)
		pcm.encode_s16(2 * i, roundi(9000.0 * (knock + ring) * envelope))
	return _wav(pcm, false)

static func _make_hum(hz: float, gain: float) -> AudioStreamWAV:
	# Whole cycles of the bass, its harmonics and the 4 Hz pulse meet at the seam.
	var frames := roundi(RATE * 0.25)
	var pcm := PackedByteArray()
	pcm.resize(2 * frames)
	for i in frames:
		var t := float(i) / RATE
		var phase := TAU * hz * t
		var pulse := 0.86 - 0.14 * cos(TAU * 4.0 * t)
		var body := sin(phase) + 0.32 * sin(2.0 * phase) + 0.14 * sin(3.0 * phase)
		pcm.encode_s16(2 * i, roundi(32767.0 * gain * body * pulse))
	return _wav(pcm, true)

static func _wav(pcm: PackedByteArray, loop: bool) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.mix_rate = RATE
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.stereo = false
	wav.data = pcm
	if loop:
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = pcm.size() >> 1
	return wav
