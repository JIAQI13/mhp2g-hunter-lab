extends Node3D

const ChargeAudio = preload("res://scripts/charge_audio.gd")
const PULL_RADIUS := 1.2
const GROUND_Y := 0.04 # Above the arena grid and axis markings.
const GLOW_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;

varying float age;

void vertex() {
	age = INSTANCE_CUSTOM.y;
}

void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float core = 1.0 - smoothstep(0.08, 0.43, r);
	float halo = 1.0 - smoothstep(0.08, 1.0, r);
	float fade = smoothstep(0.0, 0.09, age) * (1.0 - smoothstep(0.62, 1.0, age));
	ALBEDO = mix(COLOR.rgb, vec3(1.0, 0.98, 0.83), core * 0.75);
	ALPHA = COLOR.a * fade * (0.55 * core + 0.45 * halo);
}
"""

var _motes := GPUParticles3D.new()
var _sparks := GPUParticles3D.new()
var _pull := ParticleProcessMaterial.new()
var _spray := ParticleProcessMaterial.new()
var _chime := AudioStreamPlayer3D.new()

func _init() -> void:
	top_level = true
	visible = false
	var glow := ShaderMaterial.new()
	glow.shader = Shader.new()
	glow.shader.code = GLOW_SHADER

	_motes.name = "Motes"
	_motes.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD
	_pull.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE_SURFACE
	_pull.emission_sphere_radius = PULL_RADIUS
	_pull.gravity = Vector3.ZERO
	_setup(_motes, _pull, glow, Vector2(0.085, 0.085))

	_sparks.name = "Sparks"
	_sparks.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	_sparks.lifetime = 0.31
	_spray.direction = Vector3.UP
	_spray.spread = 68.0
	_spray.initial_velocity_min = 1.6
	_spray.initial_velocity_max = 3.1
	_spray.gravity = Vector3.DOWN * 13.0
	_setup(_sparks, _spray, glow, Vector2(0.035, 0.14))

	_chime.name = "TierChime"
	add_child(_chime)

func _setup(emitter: GPUParticles3D, motion: ParticleProcessMaterial, glow: ShaderMaterial, size: Vector2) -> void:
	var quad := QuadMesh.new()
	quad.size = size
	quad.material = glow
	motion.scale_min = 0.55
	motion.scale_max = 1.15
	emitter.emitting = false
	emitter.local_coords = false
	emitter.fixed_fps = 60
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emitter.draw_pass_1 = quad
	emitter.process_material = motion
	add_child(emitter)

func advance(holding: bool, level: int, center: Vector3, tip: Vector3, color: Color, rules: Resource) -> void:
	if not holding:
		if visible:
			_stop_particles()
		return
	position = center
	_sparks.position = Vector3(tip.x, GROUND_Y, tip.z) - center
	var pull := absf(rules.pull_acceleration)
	if _pull.radial_accel_min != -pull:
		_pull.radial_accel_min = -pull
		_pull.radial_accel_max = -pull
		# End at the center instead of accelerating through it when tuning the pull.
		_motes.lifetime = sqrt(2.0 * PULL_RADIUS / maxf(pull, 0.01))
	if _pull.color != color:
		_pull.color = color
		_spray.color = color
	# Only the ratio changes on a tier edge; changing amount resets live particles.
	_sparks.amount_ratio = (clampi(level, 0, 3) + 1) * 0.25
	_emit(_motes, rules.mote_count)
	_emit(_sparks, rules.spark_count)
	visible = true

func _emit(emitter: GPUParticles3D, count: int) -> void:
	if count <= 0:
		emitter.emitting = false
		emitter.visible = false
		return
	if emitter.amount != count:
		emitter.amount = count
	if not emitter.emitting:
		emitter.visible = true
		emitter.restart()

func tier(level: int, rules: Resource) -> void:
	if level < 1 or level > 3:
		return
	_chime.stream = rules.tier_sound if rules.tier_sound != null else ChargeAudio.chime_clip(1)
	_chime.volume_db = rules.tier_volume_db
	_chime.pitch_scale = maxf(0.01, 1.0 + (level - 1) * rules.pitch_step)
	_chime.play()

func _stop_particles() -> void:
	visible = false
	_motes.emitting = false
	_sparks.emitting = false

func clear() -> void:
	_stop_particles()
	_chime.stop()
