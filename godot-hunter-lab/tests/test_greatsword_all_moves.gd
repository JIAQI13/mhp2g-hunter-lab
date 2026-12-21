extends SceneTree
# 大剑全动作矩阵：在 Godot 4.8 下机器验证 PLANS 中全部 28 个非空子状态。
# 每个 sub：force_action(1,sub) 必须成功；驱动真实 HunterController/HunterAnimator
# 播放；收集每个 tick 结果里 event=="animation" 的 primary 序列与
# event=="missing_animation"；断言无 missing、且实际序列按顺序覆盖 PLANS[sub]
# 每一行声明的 clip id，并能在 1500 tick 内回到 cate=0/sub=0 待机。
#
# 用法：
#   Godot --headless --path <project> -s res://tests/test_greatsword_all_moves.gd \
#       -- --results-path /abs/result/dir
# 不传 --results-path 时回退写 res://tests/test_greatsword_all_moves_results.json。
#
# 输入策略说明（依据 scripts/hunter_controller.gd 的 _attack/_decode）：
#   * neutral：force 后 held=0 空转。绝大多数 PLANS 的后续 phase 由
#     animation_ended()/GE 窗口自动转换，此路径即可覆盖全部声明 clip。
#   * triangle_hold：CHARGE p==1 的 sub20，其第 2 行 clip 1401 只在
#     command_hold==2（三角键已完成源 3-tick 边沿识别）时才不会被
#     frame10 的 early-release 改道到 sub29/1410。这里用真实 tick 边沿
#     先完成识别（与 test_controller.gd 的三 tick 三角识别一致），再
#     force_action，并保持三角直到声明 clip 全部出现，随后松开回到待机。
#     这是合法的“按住蓄力”输入，不是直接改状态。

const AnimatorScript = preload("res://scripts/hunter_animator.gd")
const ControllerScript = preload("res://scripts/hunter_controller.gd")

const TRIANGLE: int = 0x1000
const MAX_TICKS: int = 1500
const PRIME_TICKS: int = 3

# 任务指定的 28 个非空子状态（PLANS 键：0-12,14-22,24-29；13/23 为空）。
const SUBS: Array = [
	0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12,
	14, 15, 16, 17, 18, 19, 20, 21, 22,
	24, 25, 26, 27, 28, 29
]

var animator: HunterAnimator
var controller: HunterController
var checks: Array = []
var failures: Array = []
var sub_reports: Array = []
var results_dir: String = ""
var started_msec: int = 0

func _initialize() -> void:
	started_msec = Time.get_ticks_msec()
	results_dir = _parse_results_path()
	animator = AnimatorScript.new()
	var loaded: bool = animator.load_data()
	_check("hunter_data.json loads with real clips", loaded)
	if loaded:
		controller = ControllerScript.new()
		controller.configure(animator)
		_run_matrix()
	var report: Dictionary = _build_report()
	_write_results(report)
	print("GREATSWORD ALL MOVES: %d checks / %d failures across %d subs; dir=%s" % [
		checks.size(), failures.size(), SUBS.size(), results_dir])
	for failure in failures:
		print("ASSERT FAIL: ", failure)
	quit(0 if failures.is_empty() else 1)

func _parse_results_path() -> String:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	for i in range(args.size()):
		var arg: String = args[i]
		if arg == "--results-path":
			if i + 1 < args.size():
				return args[i + 1]
		elif arg.begins_with("--results-path="):
			return arg.get_slice("=", 1)
	return ""

func _check(name: String, condition: bool) -> void:
	if condition:
		checks.append(name)
	else:
		failures.append(name)

func _plan_clips(sub: int) -> Array:
	var rows: Array = ControllerScript.PLANS[sub]
	var clips: Array = []
	for row in rows:
		var clip_id: int = int(row[0])
		if not clips.has(clip_id):
			clips.append(clip_id)
	return clips

func _run_matrix() -> void:
	# 全局契约检查：PLANS 的非空键集合必须恰好是任务给定的 28 个。
	var plan_keys: Array = []
	for key in ControllerScript.PLANS.keys():
		plan_keys.append(int(key))
	plan_keys.sort()
	_check("PLANS has exactly the 28 declared non-empty GS subs", plan_keys == SUBS)

	# 所有 PLANS 声明 clip 都必须在真实 hunter_data 中存在（group0 键）。
	var missing_data_clips: Array = []
	for sub in SUBS:
		for clip_id in _plan_clips(sub):
			if not animator.data.clips.has("%d:0" % clip_id):
				missing_data_clips.append(clip_id)
	_check("every PLANS clip id resolves in hunter_data clips", missing_data_clips.is_empty())

	# 空状态 13/23 必须被 force_action 拒绝。
	controller.reset()
	_check("empty GS sub13 rejected", not controller.force_action(1, 13))
	_check("empty GS sub23 rejected", not controller.force_action(1, 23))

	for sub in SUBS:
		_run_sub(sub)

func _run_sub(sub: int) -> void:
	var required: Array = _plan_clips(sub)
	var report: Dictionary = {
		"sub": sub,
		"required_clips": required,
		"force_accepted": false,
		"missing_animations": [],
		"profiles": {},
		"selected_profile": "",
		"covered_clips": [],
		"missing_clips": [],
		"ordered_coverage": false,
		"covers_all": false,
		"completed": false,
		"ticks": 0,
		"animation_sequence": [],
		"primary_sequence": []
	}

	# 策略 1：neutral（force 后 held=0）。
	var neutral: Dictionary = _drive(sub, "neutral", 0, false)
	report.profiles["neutral"] = neutral
	report.force_accepted = neutral.accepted

	# 汇总所有策略中的 missing_animation（任何输入下缺 clip 都是硬错误）。
	var all_missing: Array = []
	for profile_name in report.profiles:
		for primary in report.profiles[profile_name].missing_animations:
			if not all_missing.has(primary):
				all_missing.append(primary)
	report.missing_animations = all_missing

	# 选择第一个满足“按顺序覆盖全部声明 clip 且回到待机”的策略。
	var selected: Dictionary = neutral
	var selected_name: String = "neutral"
	if not bool(neutral.ordered_coverage) or not bool(neutral.completed):
		var hold: Dictionary = _drive(sub, "triangle_hold", TRIANGLE, true)
		report.profiles["triangle_hold"] = hold
		if bool(hold.ordered_coverage) and bool(hold.completed):
			selected = hold
			selected_name = "triangle_hold"
		elif not bool(neutral.ordered_coverage):
			# neutral 不满足时也保留 hold 作为诊断选择。
			selected = hold
			selected_name = "triangle_hold"

	report.selected_profile = selected_name
	report.completed = bool(selected.completed)
	report.ticks = int(selected.ticks)
	report.animation_sequence = selected.animation_sequence
	report.primary_sequence = selected.primary_sequence
	report.ordered_coverage = bool(selected.ordered_coverage)
	report.covers_all = bool(selected.covers_all)
	report.covered_clips = selected.covered_clips
	report.missing_clips = selected.missing_clips

	sub_reports.append(report)

	# 任务要求的三条核心断言 + 终止断言。
	_check("GS%02d force_action accepted" % sub, bool(report.force_accepted))
	_check("GS%02d no missing_animation" % sub, all_missing.is_empty())
	_check("GS%02d PLANS clips covered by %s (%d/%d)" % [
		sub, selected_name, int(selected.covered_clips.size()), required.size()],
		bool(selected.covers_all) and bool(selected.ordered_coverage))
	_check("GS%02d returns to idle within %d ticks" % [sub, MAX_TICKS], bool(selected.completed))

func _drive(sub: int, profile: String, held_button: int, prime_recognition: bool) -> Dictionary:
	controller.reset()
	# 与 test_controller.gd 的 28 状态画廊一致：显式进入拔刀（flags410 bit3），
	# 这样结束待机走真实拔刀 idle 1001，且 GS 攻击消费者处于拔刀上下文。
	controller.state.flags410 |= 8

	var prime_ticks: int = 0
	if prime_recognition:
		# 用真实按下沿完成源 _decode 的三角键识别（第 1 拍沿、第 2 拍、第 3 拍 hold=2）。
		for _i in range(PRIME_TICKS):
			controller.tick(held_button, 0, 0, 0)
			prime_ticks += 1

	var accepted: bool = controller.force_action(1, sub)

	var animation_sequence: Array = []
	var primary_sequence: Array = []
	var missing: Array = []
	var ticks: int = 0
	var completed: bool = false
	var all_required_seen: bool = false

	for i in range(MAX_TICKS):
		var held: int = 0
		if profile == "triangle_hold":
			# 声明 clip 未全部出现前保持三角按住；出现后松开，让收尾 release 自然结束。
			held = held_button if not all_required_seen else 0
		var result: Dictionary = controller.tick(held, 0, 0, 0)
		ticks += 1
		for event in result.get("events", []):
			var event_name: String = String(event.get("event", ""))
			if event_name == "animation":
				var primary: int = int(event.get("primary", -1))
				animation_sequence.append(primary)
				if primary_sequence.is_empty() or int(primary_sequence[-1]) != primary:
					primary_sequence.append(primary)
			elif event_name == "missing_animation":
				var missing_primary: int = int(event.get("primary", -1))
				if not missing.has(missing_primary):
					missing.append(missing_primary)
		var coverage: Dictionary = _coverage(animation_sequence, _plan_clips(sub))
		all_required_seen = bool(coverage.ordered)
		if int(controller.state.cate) == 0 and int(controller.state.sub) == 0:
			completed = true
			break

	var final_coverage: Dictionary = _coverage(animation_sequence, _plan_clips(sub))
	return {
		"profile": profile,
		"accepted": accepted,
		"prime_ticks": prime_ticks,
		"ticks": ticks,
		"completed": completed,
		"animation_sequence": animation_sequence,
		"primary_sequence": primary_sequence,
		"missing_animations": missing,
		"covered_clips": final_coverage.covered,
		"missing_clips": final_coverage.missing,
		"ordered_coverage": final_coverage.ordered,
		"covers_all": final_coverage.all,
		"end_cate": int(controller.state.cate),
		"end_sub": int(controller.state.sub),
		"end_primary": int(controller.state.primary),
	}

# 贪心顺序子序列覆盖：required 按 PLANS 行序必须能在实际 animation 事件序列中按序找到。
func _coverage(sequence: Array, required: Array) -> Dictionary:
	var covered: Array = []
	var cursor: int = 0
	for raw_primary in sequence:
		var primary: int = int(raw_primary)
		if cursor < required.size() and primary == int(required[cursor]):
			covered.append(primary)
			cursor += 1
	var ordered: bool = cursor == required.size()
	var missing: Array = []
	for clip_id in required:
		if not sequence.has(clip_id):
			missing.append(clip_id)
	return {
		"covered": covered,
		"missing": missing,
		"ordered": ordered,
		"all": ordered and missing.is_empty(),
	}

func _build_report() -> Dictionary:
	var passed_checks: int = checks.size()
	var failed_checks: int = failures.size()
	var subs_covered: int = 0
	var subs_with_missing_anim: int = 0
	for report in sub_reports:
		if bool(report.covers_all):
			subs_covered += 1
		if not report.missing_animations.is_empty():
			subs_with_missing_anim += 1
	return {
		"schema_version": 1,
		"suite": "test_greatsword_all_moves",
		"engine": Engine.get_version_info().string,
		"engine_full": Engine.get_version_info(),
		"started_unix_ms": started_msec,
		"elapsed_ms": Time.get_ticks_msec() - started_msec,
		"sub_count": SUBS.size(),
		"subs_coverage_complete": subs_covered,
		"subs_with_missing_animation": subs_with_missing_anim,
		"check_count": passed_checks,
		"failure_count": failed_checks,
		"checks": checks,
		"failures": failures,
		"all_passed": failures.is_empty(),
		"results_dir": results_dir,
		"input_profiles": ["neutral(held=0)", "triangle_hold(real 3-tick recognition + hold until PLANS seen)"],
		"notes": [
			"neutral 画廊路径与 tests/test_controller.gd 的 28 状态精确序列一致；",
			"sub20(CHARGE p=1) 在 neutral 下于 clip1431 frame10 因 command_hold!=2 走 early-release 改道 sub29/1410，故不播放 PLANS 第2行 1401；",
				"使用真实三角键边沿识别(hold=2)后，sub20 完整播放 [1431,1401,1428,1001]，与按住蓄力语义一致；该改道已被 test_controller 的 expected_sequences 锁定为既有契约，非缺失 clip。"
		],
		"subs": sub_reports,
	}

func _write_results(report: Dictionary) -> void:
	var path: String
	if not results_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(results_dir)
		path = results_dir.path_join("greatsword_all_moves_results.json")
	else:
		path = "res://tests/test_greatsword_all_moves_results.json"
	var output: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if output == null:
		push_error("cannot write results to %s (error %d)" % [path, FileAccess.get_open_error()])
		# 即使无法写文件，也至少把报告打到 stdout。
		print(JSON.stringify(report))
		return
	output.store_string(JSON.stringify(report, "\t"))
	output.close()
	print("WROTE ", path)
