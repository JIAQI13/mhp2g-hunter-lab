extends SceneTree

const Controller = preload("res://scripts/hunter_controller.gd")
const Results = preload("res://tests/results_writer.gd")
const FILE_NAME := "gs_frame_parity_results.json"
const BONES := 21
const MAX_TICKS := 4096
const WIDTHS := {"currentframe": 2, "channels": BONES * 9, "scale": BONES * 3,
	"local": BONES * 12, "world": BONES * 12, "root": 3, "root_delta": 3}

# Observe the actual target before blending and root clearing. Setter snapshots
# are excluded by clearing the times immediately before each exported tick.
class ObservedAnimator extends HunterAnimator:
	var sample_times: Array[float] = []
	var target_root: Vector3
	var channels := PackedFloat32Array()

	func _init() -> void:
		channels.resize(BONES * 9)

	func _sample_values(node: Dictionary, bone: int, time: float) -> Array:
		var values := super._sample_values(node, bone, time)
		for k in range(9):
			channels[9 * bone + k] = values[k]
		return values

	func _sample(clip: Dictionary, time: float, floating: bool = false) -> Dictionary:
		var sampled := super._sample(clip, time, floating)
		var root := int(data.get("root_bone", 1))
		if sampled.has(root):
			target_root = sampled[root].origin
		sample_times.append(time if floating else floorf(time))
		return sampled

var animator := ObservedAnimator.new()
var output: FileAccess
var frame_count := 0
var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	var dir := Results.directory()
	if dir.is_empty() or DirAccess.make_dir_recursive_absolute(dir) != OK:
		push_error("Invalid results directory: " + dir)
		quit(1)
		return
	var path := dir.path_join(FILE_NAME)
	output = FileAccess.open(path, FileAccess.WRITE)
	if output == null:
		push_error("Cannot open %s: %s" % [path, error_string(FileAccess.get_open_error())])
		quit(1)
		return
	# Stream one v1 object rather than keeping all pose arrays in memory.
	if _check("write header", output.store_string("{\"version\":1,\"frames\":[\n")):
		_run()
	var footer := "\n],\"checks\":%d,\"failures\":%s}\n" % [checks, JSON.stringify(failures)]
	if not output.store_string(footer) or output.get_error() != OK:
		failures.append("write failed: " + path)
	output.close()
	print("GS FRAME PARITY: %d frames, %d checks, %d failures: %s" % [
		frame_count, checks, failures.size(), path])
	for failure in failures:
		print("ASSERT FAIL: ", failure)
	quit(0 if failures.is_empty() else 1)

func _check(label: String, ok: bool) -> bool:
	checks += 1
	if not ok:
		failures.append(label)
	return ok

func _run() -> void:
	if not _check("load hunter data", animator.load_data()):
		return
	if not _check("v1 requires 21 bones, a root and two tracks", animator.data.bones.size() == BONES
			and int(animator.data.get("root_bone", 1)) >= 0 and animator.tracks.size() == 2):
		return
	_scalar_examples()
	var pairs: Array[int] = []
	for primary in range(1400, 1500):
		var first: bool = animator.data.clips.has("%d:0" % primary)
		var second: bool = animator.data.clips.has("%d:1" % (primary + 100))
		if _check("unpaired GS clip %d" % primary, first == second) and first:
			pairs.append(primary)
	_check("expected 27 GS pairs, found %d" % pairs.size(), pairs.size() == 27)
	for mode in ["integer", "half"]:
		var completed := 0
		for primary in pairs:
			if _segment(mode, -1, -1, [primary, 0, 0], 1.0 if mode == "integer" else 0.5):
				completed += 1
		_check("%s: completed %d/%d pairs" % [mode, completed, pairs.size()], completed == pairs.size())
	_run_phases()

func _scalar_examples() -> void:
	# Locked scalar f32 oracle examples (not PSP hardware samples).
	# 08862fd8: round the reciprocal and each coefficient, not just the result.
	_check("1401 t=1 bone 2 Ty", animator._sample(animator.data.clips["1401:0"], 1.0)[2].origin.y == 73.2986068725586)
	_check("1404 t=21 root Tz", animator._root("1404:0", 21.0).z == -153.2672576904297)
	_check("1404 t=22 delta Z", animator._root_delta("1404:0", 21.0, 22.0).z == -248275.0 / 65536.0)
	_check("blend phase f32(1/3)", HunterAnimator._blend_weight(0.3333333432674408) == 0.25925928354263306)
	# 08863190 scales after interpolation; 088632d0 uses quarter turns.
	if _check("1407 peak setup", animator.set_animation(1407, 0, 207)):
		var pose := animator.tick(1.0)
		_check("1407 t=207 bone 14 local Z.x", absf(pose.pose[14].basis.z.x - (-0.08065906912088394)) <= 1e-7)

func _run_phases() -> void:
	var subs := Controller.PLANS.keys()
	subs.sort()
	var states := 0
	var segments := 0
	for sub in subs:
		var plan: Array = Controller.PLANS[sub]
		if not _check("sub %d: empty plan" % sub, not plan.is_empty()):
			continue
		if not _check("sub %d: prime idle" % sub, animator.set_animation(1001, 0, 0)
				and not animator.tick(0.0).is_empty()):
			continue
		var completed := 0
		for phase in range(plan.size()):
			if not _segment("phase", sub, phase, plan[phase], 2.0):
				break
			completed += 1
			segments += 1
		if completed == plan.size():
			states += 1
	_check("completed %d/28 states" % states, states == 28)
	_check("completed %d/52 phase segments" % segments, segments == 52)

func _segment(mode: String, sub: int, phase: int, args: Array, step: float) -> bool:
	var label := "%s sub=%d phase=%d clip=%d" % [mode, sub, phase, args[0]]
	if not _check(label + ": set_animation", animator.set_animation(args[0], args[1], args[2])):
		return false
	var primary: Dictionary = animator.tracks[0]
	var secondary: Dictionary = animator.tracks[1]
	if not _check(label + ": bound pair", primary.clip == "%d:0" % args[0]
			and secondary.clip == "%d:1" % (args[0] + 100)):
		return false
	# Only the last blend tick advances. Count the inactive endpoint as a row.
	var expected := floori((primary.end - args[2]) / step) + 1 + maxi(0, primary.blend_remaining - 1)
	var before := frame_count
	for index in range(MAX_TICKS):
		var frame: float = primary.currentframe
		animator.sample_times.clear()
		animator.channels.fill(NAN)
		var tick := animator.tick(step)
		var key := "%s index=%d" % [label, index]
		if not _check(key + ": incomplete tick", _complete_tick(tick)):
			return false
		var row := {"mode": mode, "sub": sub, "phase": phase, "index": index,
			"clip": primary.clip, "secondary": secondary.clip, "step": step,
			"frame": frame, "sample": animator.sample_times[0], "currentframe": tick.frames,
			"events": tick.events, "active": tick.active, "channels": Array(animator.channels),
			"scale": _scales(), "local": _transforms(tick.pose), "world": _transforms(tick.world_pose),
			"root": _xyz(animator.target_root), "root_delta": _xyz(tick.root_delta)}
		if not _valid_row(row, key):
			return false
		var prefix := "" if frame_count == 0 else ",\n"
		if not _check(key + ": write", output.store_string(prefix + JSON.stringify(row, "", false, true))):
			return false
		frame_count += 1
		if not tick.active[0]:
			return _check("%s: wrote %d/%d frames" % [label, frame_count - before, expected],
				frame_count - before == expected)
	return _check(label + ": missing inactive tick", false)

func _complete_tick(tick: Dictionary) -> bool:
	if animator.sample_times.size() != 2 or animator._node_pose.size() != BONES:
		return false
	for field in ["frames", "events", "active"]:
		if not tick.get(field) is Array or tick[field].size() != 2:
			return false
	for group in range(2):
		if not is_finite(animator.sample_times[group]) or not tick.events[group] is String \
				or tick.events[group].is_empty() or not tick.active[group] is bool:
			return false
	return tick.get("root_delta") is Vector3 and tick.get("pose") is Array and tick.pose.size() == BONES \
		and tick.get("world_pose") is Array and tick.world_pose.size() == BONES

func _xyz(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

func _scales() -> Array:
	var values := []
	for node in animator._node_pose:
		values.append_array(_xyz(node.scale))
	return values

func _transforms(poses: Array) -> Array:
	var values := []
	for pose in poses:
		values.append_array(_xyz(pose.origin))
		values.append_array(_xyz(pose.basis.x))
		values.append_array(_xyz(pose.basis.y))
		values.append_array(_xyz(pose.basis.z))
	return values

func _valid_row(row: Dictionary, key: String) -> bool:
	if not _check(key + ": non-finite clock", is_finite(row.frame) and is_finite(row.step) and is_finite(row.sample)):
		return false
	for field in WIDTHS:
		var values: Array = row[field]
		if not _check(key + ": wrong width " + field, values.size() == WIDTHS[field]):
			return false
		for i in range(values.size()):
			if not is_finite(values[i]):
				return _check("%s: non-finite %s[%d]" % [key, field, i], false)
	return true
