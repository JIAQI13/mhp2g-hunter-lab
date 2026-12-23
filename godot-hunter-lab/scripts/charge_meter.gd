extends Control

signal filled
signal tier_up(tier: int)

const Controller = preload("res://scripts/hunter_controller.gd")
const ChargeAudio = preload("res://scripts/charge_audio.gd")
const GOLD := Color("ffda75")
const MINT := Color("85f1d0")
var caption := Label.new()
var chime := AudioStreamPlayer.new()
var hum := AudioStreamPlayer.new()
var level := 0
var progress := 0
var _highest_tier := 0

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
	chime.stream = ChargeAudio.chime_clip(3)
	add_child(chime)
	add_child(hum)
	hide()

# The controller stores state.level only on release. Read the live counter instead.
func sample(controller: Controller) -> void:
	var state: Dictionary = controller.state
	var up := controller.upswing
	if up.holding:
		level = up.level
		progress = up.progress()
		caption.text = "上撩已满   ·   松开任一键" if level == 3 else "上撩蓄力   %d / 3" % level
	elif state.cate != 1 or not Controller.CHARGE.has(state.sub) or state.phase != 2 \
			or state.aux != 0 or state.charge <= 0 or not (int(state.held) & Controller.TRIANGLE):
		clear()
		return
	else:
		level = controller.charge_level(state.charge)
		progress = mini(80, controller.effective_charge(state.charge))
		caption.text = "蓄力已满   ·   松开 J / Y" if level == 3 else "蓄力   %d / 3" % level
	show()
	caption.modulate = GOLD if level == 3 else MINT
	queue_redraw()

	var loop := ChargeAudio.hum_clip(level)
	if hum.stream != loop:
		hum.stream = loop
		_set_playing(hum, true)
	# Live skill changes can lower the meter, but cannot rearm a cue mid-hold.
	if level > _highest_tier:
		_highest_tier = level
		if not up.holding:
			chime.stream = ChargeAudio.chime_clip(level)
			_set_playing(chime, true)
		tier_up.emit(level)
		if level == 3:
			filled.emit()

func _set_playing(player: AudioStreamPlayer, active: bool) -> void:
	if not active:
		player.stop()
	elif DisplayServer.get_name() != "headless":
		player.play()

# Release or interruption: the one-shot may still ring out.
func clear() -> void:
	if hum.stream != null:
		_set_playing(hum, false)
		hum.stream = null
	_highest_tier = 0
	level = 0
	progress = 0
	hide()

func silence() -> void:
	clear()
	_set_playing(chime, false)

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
