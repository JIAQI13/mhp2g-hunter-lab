extends Control

signal filled

const Controller = preload("res://scripts/hunter_controller.gd")
const GOLD := Color("ffda75")
const MINT := Color("85f1d0")
var caption := Label.new()
var chime := AudioStreamPlayer.new()
var level := 0
var progress := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	size = Vector2(320, 68)
	offset_left = -160
	offset_right = 160
	offset_top = 24
	offset_bottom = 92
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.add_theme_font_size_override("font_size", 21)
	caption.position = Vector2(0, 7)
	caption.size = Vector2(size.x, 34)
	add_child(caption)
	chime.stream = _make_chime()
	add_child(chime)
	hide()

# The controller stores state.level only on release. Read the live counter instead.
func sample(controller: Controller) -> void:
	var state: Dictionary = controller.state
	if state.cate != 1 or not Controller.CHARGE.has(state.sub) or state.phase != 2 \
			or state.aux != 0 or state.charge <= 0 or not (int(state.held) & Controller.TRIANGLE):
		clear()
		return
	var previous := level
	level = controller.charge_level(state.charge)
	progress = mini(80, controller.effective_charge(state.charge))
	show()
	if level == 3 and previous != 3:
		if DisplayServer.get_name() != "headless":
			chime.play()
		filled.emit()
	caption.text = "蓄力已满   ·   松开 J / Y" if level == 3 else "蓄力   %d / 3" % level
	caption.modulate = GOLD if level == 3 else MINT
	queue_redraw()

func clear() -> void:
	level = 0
	progress = 0
	hide()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("101d29ef"))
	var color := GOLD if level == 3 else MINT
	draw_rect(Rect2(0, 0, size.x, 2), color)
	var start := 0
	for end in [30, 60, 80]:
		var bar := Rect2(16 + start * 3.6, 48, (end - start) * 3.6 - 3, 8)
		draw_rect(bar, Color("384e58"))
		bar.size.x *= clampf(inverse_lerp(start, end, progress), 0.0, 1.0)
		draw_rect(bar, color)
		start = end

static func _make_chime() -> AudioStreamWAV:
	var sound := AudioStreamWAV.new()
	sound.mix_rate = 22050
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	var samples := PackedByteArray()
	samples.resize(2 * int(sound.mix_rate * 0.24))
	for i in range(0, samples.size(), 2):
		var t := i * 0.5 / sound.mix_rate
		var envelope := minf(t * 200, 1.0) * exp(-22 * t)
		var tone := sin(TAU * 880 * t) + 0.5 * sin(TAU * 1320 * t)
		samples.encode_s16(i, int(9000 * tone * envelope))
	sound.data = samples
	return sound
