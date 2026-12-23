extends Resource

@export_group("Timing")
## Seconds in clip 1407 at normal speed, not time since pressing both buttons.
@export_range(1.1, 1.3, 0.01, "suffix:s") var hold_frame_time := 1.10
@export_range(1.4, 1.7, 0.01, "suffix:s") var peak_frame_time := 94.0 / 60.0
@export_range(1.0, 1.6, 0.01) var swing_speed := 1.4
## Cumulative simulation seconds from the first held pose. X/Y/Z = tiers 1/2/3.
@export var tier_seconds := Vector3(0.4, 0.9, 1.5)
@export_range(0.0, 5.0, 0.01, "suffix:s") var full_grace := 0.5
@export var continuous_power := false
@export_group("Combat")
## X/Y/Z = tiers 1/2/3. A tap always uses the original record at 1x.
@export var damage := Vector3(1.45, 2.0, 2.8)
@export var stagger := Vector3(1.1, 1.3, 1.6)
@export_range(0.0, 0.2, 0.005, "suffix:s") var extra_hit_slow := 0.045
@export_group("Stance and light")
@export_range(0.0, 2.0, 0.05, "suffix:cm") var breath_cm := 0.55
@export_range(0.1, 3.0, 0.05, "suffix:Hz") var breath_hz := 1.25
@export_range(0.0, 3.0, 0.1, "suffix:cm") var drop_per_tier := 1.6
@export_range(0.0, 2.0, 0.05) var shrug_scale := 1.0
@export_range(0.0, 0.8, 0.01, "suffix:cm") var tremor_cm := 0.32
@export_range(1.0, 20.0, 0.5, "suffix:Hz") var tremor_hz := 11.0
@export var warm := Color("ffda54")
@export var orange := Color("ff8218")
@export var red := Color("ff2334")
@export_range(0.0, 4.0, 0.05) var glow_energy := 1.0
@export_range(0.0, 8.0, 0.1) var glow_flash := 3.0
@export_range(0.04, 0.6, 0.01, "suffix:s") var flash_seconds := 0.22
@export_group("Particles")
@export_range(0, 256) var mote_count := 64
@export_range(0, 256) var spark_count := 48
@export_range(1.0, 30.0, 0.1) var pull_acceleration := 8.0
@export_group("Camera and feedback")
@export_range(0.0, 12.0, 0.1) var fov_pull := 5.0
@export_range(0.0, 10.0, 0.1) var fov_kick := 3.5
@export_range(0.0, 0.12, 0.001, "suffix:m") var release_kick := 0.045
@export_range(0.0, 2.0, 0.05) var hit_kick_scale := 1.0
@export_range(0.0, 1.0, 0.05) var rumble_scale := 1.0
@export var tier_sound: AudioStream
@export_range(-40.0, 6.0, 0.5, "suffix:dB") var tier_volume_db := 0.0
@export_range(0.01, 0.5, 0.01) var pitch_step := 0.15

func tint(level: int) -> Color:
	return warm if level <= 1 else orange if level == 2 else red
