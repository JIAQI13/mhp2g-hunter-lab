extends RefCounted

const UNITS_PER_METER := 100.0
var _last_hit_step := -1

func reset() -> void:
	_last_hit_step = -1

func resolve(pose: Dictionary, origin: Vector3, player: HunterController) -> Dictionary:
	if not pose.get("stage") is String or pose.stage != "active":
		return {}
	if not pose.get("step_id") is int or pose.step_id <= _last_hit_step:
		return {}
	if not pose.get("center") is Vector3 or not pose.get("radius") is float \
			or not is_finite(pose.radius) or pose.radius <= 0.0:
		return {}
	if not pose.get("damage") is int or not pose.get("impact") is int:
		return {}
	if player == null or not player.state.get("ready", false) or player.state.hp <= 0:
		return {}
	if not player.attack_collision_allowed() or player.state.air280 != 0:
		return {}

	# Match HuntSession: the event is in meters, the hunter and incoming source in controller units.
	var landing: Vector3 = origin + pose.center
	var source := landing * UNITS_PER_METER
	var feet: Vector3 = player.state.position
	if not source.is_finite() or not feet.is_finite() or not is_equal_approx(feet.y, player.state.floor_height):
		return {}
	var shape = pose.get("shape", "disk")
	if not shape is String:
		return {}
	var inner := 0.0
	match shape:
		"disk":
			pass
		"lane":
			if not pose.get("lane_end") is Vector3:
				return {}
			var end: Vector3 = (origin + pose.lane_end) * UNITS_PER_METER
			var axis := Vector2(end.x - source.x, end.z - source.z)
			var length_sq := axis.length_squared()
			if not end.is_finite() or not is_finite(length_sq) or length_sq <= 0.0:
				return {}
			# Clamp the ground projection to include both round caps, not an infinite strip.
			var offset := Vector2(feet.x - source.x, feet.z - source.z)
			var t := clampf(offset.dot(axis) / length_sq, 0.0, 1.0)
			source = source.lerp(end, t)
			landing = source / UNITS_PER_METER
		"ring":
			if not (pose.get("inner") is float or pose.get("inner") is int):
				return {}
			if not is_finite(pose.inner) or pose.inner <= 0.0 or pose.inner >= pose.radius:
				return {}
			inner = pose.inner * UNITS_PER_METER
		_:
			return {}

	var distance_sq := Vector2(feet.x - source.x, feet.z - source.z).length_squared()
	var radius: float = pose.radius * UNITS_PER_METER
	if not is_finite(distance_sq) or distance_sq < inner * inner or distance_sq > radius * radius:
		return {}

	var queued := player.queue_incoming(pose.damage, pose.impact, HuntSession._yaw(source, feet))
	if queued.get("duplicate", false) or queued.status not in ["pending", "guarded"]:
		return {}
	# Step IDs increase globally. Only an accepted contact closes this window.
	_last_hit_step = pose.step_id
	return {"event": "incoming_contact", "status": queued.status, "position": landing,
		"damage": pose.damage, "impact": pose.impact, "step_id": pose.step_id}
