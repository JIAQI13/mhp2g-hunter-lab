extends SceneTree

const Results = preload("res://tests/results_writer.gd")
const SCRIPT := "res://scripts/charge_aura.gd"
const CENTER := Vector3(2.5, 1.15, -4.0)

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
	var script = load(SCRIPT) if ResourceLoader.exists(SCRIPT) else null
	check(script != null and script.can_instantiate(), "load charge aura")
	if failures.is_empty():
		var parent := Node3D.new()
		parent.position = Vector3(3, 2, 1)
		parent.rotation.y = 0.6
		root.add_child(parent)
		var aura = script.new()
		parent.add_child(aura)
		check(aura is Node3D and not aura.visible, "starts hidden in 3D")
		check(aura.has_method("pulse") and aura.has_method("advance") and aura.has_method("clear"), "aura API")
		if failures.is_empty():
			_exercise(aura)
		parent.free()
	var written := Results.write("charge_aura_results.json", {
		"checks": checks, "failures": failures, "samples": samples,
	})
	quit(0 if written and failures.is_empty() else 1)

func _exercise(aura) -> void:
	var display := aura.get_child(0) as MeshInstance3D
	check(display != null and display.mesh is ArrayMesh and display.mesh.get_surface_count() == 1,
		"one native mesh surface")
	if not failures.is_empty():
		return
	var mesh := display.mesh
	var mat := display.material_override as ShaderMaterial
	check(mat != null and mat.shader != null and mat.shader.get_mode() == Shader.MODE_SPATIAL
		and not mat.shader.code.contains("TIME"), "explicit spatial shader clock")
	if not failures.is_empty():
		return
	var shader := mat.shader
	check(display.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "no shadow")
	aura.advance(0.15, CENTER, 1, 0.0)
	check(not aura.visible, "waiting is not anticipation")
	aura.advance(0.0, CENTER, 0, 1.0)
	check(not aura.visible, "no next tier suppresses gathering")

	var last_power := -1.0
	var last_green := 1.0
	for tier in range(1, 4):
		var label := "tier %d: " % tier
		aura.advance(0.03, CENTER, tier, 0.2)
		var outer: float = mat.get_shader_parameter(&"ring_radius")
		check(display.is_visible_in_tree() and display.global_position.is_equal_approx(CENTER),
			label + "world center, including transformed parent")
		aura.advance(0.06, CENTER, tier, 0.6)
		var middle: float = mat.get_shader_parameter(&"ring_radius")
		aura.advance(0.06, CENTER, tier, 1.0)
		var inner: float = mat.get_shader_parameter(&"ring_radius")
		var tint: Color = mat.get_shader_parameter(&"ring_color")
		check(outer > middle and middle > inner and inner > 0.0, label + "150 ms inward sweep")
		check(mat.get_shader_parameter(&"pulse_phase") == 1.0, label + "no implicit pulse")
		aura.pulse(tier)
		var color: Color = mat.get_shader_parameter(&"pulse_color")
		var power: float = mat.get_shader_parameter(&"pulse_power")
		check(aura.visible and mat.get_shader_parameter(&"pulse_phase") == 0.0
			and mat.get_shader_parameter(&"ring_radius") == 0.0, label + "instant flash replaces ring")
		check(color.r > 0.9 and color.g < last_green and color.b < 0.3 and tint.g == color.g,
			label + "yellow through orange to red, matching ring")
		check(power > last_power, label + "increasing pulse strength")
		last_green = color.g
		last_power = power
		var moved := CENTER + Vector3.RIGHT
		aura.advance(0.06, moved, 0, 0.0)
		var phase: float = mat.get_shader_parameter(&"pulse_phase")
		check(aura.visible and phase > 0.0 and phase < 1.0 and display.global_position.is_equal_approx(moved),
			label + "tail follows release")
		aura.advance(0.0, moved, 0, 0.0)
		check(mat.get_shader_parameter(&"pulse_phase") == phase, label + "redraw does not age pulse")
		aura.advance(0.4, moved, 0, 0.0)
		check(not aura.visible, label + "tail ends without another pulse")
		samples[tier] = {"radii": [outer, middle, inner], "color": color.to_html(), "power": power, "phase_60ms": phase}

	aura.pulse(1)
	for i in 10:
		aura.advance(0.02, CENTER, 0, 0.0)
	check(not aura.visible, "split frames end at the 200 ms boundary")
	aura.pulse(1)
	aura.advance(0.21, CENTER, 2, 0.6)
	check(aura.visible and mat.get_shader_parameter(&"pulse_phase") == 1.0
		and mat.get_shader_parameter(&"ring_radius") > 0.0, "expiring pulse leaves the next ring intact")

	aura.pulse(1)
	for i in 6:
		aura.advance(0.01, CENTER, 2, 0.5)
	check(is_equal_approx(mat.get_shader_parameter(&"pulse_phase"), samples[1].phase_60ms),
		"same age across frame partitions")
	check(mat.get_shader_parameter(&"ring_radius") > 0.0
		and mat.get_shader_parameter(&"pulse_color").to_html() == samples[1].color
		and mat.get_shader_parameter(&"ring_color").g < mat.get_shader_parameter(&"pulse_color").g,
		"next ring and old pulse have independent colors")
	aura.advance(0.01, CENTER, 2, 0.0)
	check(aura.visible and mat.get_shader_parameter(&"ring_radius") == 0.0, "cancel only anticipation")
	aura.pulse(2)
	check(mat.get_shader_parameter(&"pulse_phase") == 0.0, "new tier restarts the flash")
	aura.advance(0.02, CENTER, 3, 0.3)
	aura.clear()
	aura.clear()
	check(not aura.visible and mat.get_shader_parameter(&"ring_radius") == 0.0
		and mat.get_shader_parameter(&"pulse_phase") == 1.0, "clear cancels both layers")
	aura.advance(0.0, CENTER, 1, 0.5)
	aura.advance(0.0, CENTER, 0, 0.0)
	check(not aura.visible, "no stale tail on reuse")
	check(aura.get_child_count() == 1 and aura.get_child(0) == display and display.mesh == mesh
		and display.material_override == mat and mat.shader == shader, "reuse mesh, shader and material")
