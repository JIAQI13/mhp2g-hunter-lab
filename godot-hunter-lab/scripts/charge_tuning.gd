extends Resource

# Durations are combat calls, not render frames. The lab speed slider scales all of them.
@export_group("精准松手")
@export_range(1, 10) var perfect_ticks := 6
@export_range(1.0, 1.9, 0.05) var power_multiplier := 1.2
@export_range(0.5, 1.0, 0.05) var charge_time_ratio := 0.7
@export_range(60, 360) var reward_ticks := 180
@export_group("铁山靠")
@export_range(4, 20) var shoulder_ticks := 12
@export_range(10.0, 100.0) var advance_cm := 55.0
@export_range(0.0, 0.9, 0.05) var reduction := 0.6
@export_range(10, 300) var cost := 75
@export_group("上撩相杀")
@export_range(8, 60) var riposte_ticks := 30
