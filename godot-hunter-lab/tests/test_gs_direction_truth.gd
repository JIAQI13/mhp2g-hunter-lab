extends SceneTree
# 大剑方向变体真值表测试。
# 权威来源：decomp_ovl/09b9e018.c（_combo 选择器）与 decomp_ovl/09b9d7b8.c（RELEASE 入口 yaw），
# 谓词 FUN_09a86990（decomp_ovl/09a86990.c）数字模式即 held&mask；
# 契约 hunter_greatsword_contract.json 的 expression 记录角度扇区：
#   0x200000 = 左侧扇区, 0x800000 = 右侧扇区。
# 本测试以【原始掩码语义】锁定路由，防止端口左右极性再次漂移。

const AnimatorScript = preload("res://scripts/hunter_animator.gd")
const ControllerScript = preload("res://scripts/hunter_controller.gd")

const LEFT := 0x200000
const RIGHT := 0x800000

var checks: Array = []
var failures: Array = []

func _initialize() -> void:
	var animator = AnimatorScript.new()
	_check("animator load", animator.load_data())
	if failures.is_empty():
		var controller = ControllerScript.new()
		controller.configure(animator)
		_run_combo_table(controller)
		_run_release_yaw(controller)
	var results := {"engine": Engine.get_version_info().string, "passed": checks.size(),
		"failed": failures.size(), "checks": checks, "failures": failures,
		"source": "decomp_ovl/09b9e018.c + 09b9d7b8.c + 09a86990.c + hunter_greatsword_contract.json"}
	var out_path = _results_path()
	var output = FileAccess.open(out_path, FileAccess.WRITE)
	if output != null:
		output.store_string(JSON.stringify(results, "\t"))
	# 同时写一份到 tests/ 默认位置，保持与其它套件一致。
	var local = FileAccess.open("res://tests/gs_direction_truth_results.json", FileAccess.WRITE)
	if local != null:
		local.store_string(JSON.stringify(results, "\t"))
	print("GS DIRECTION TRUTH ", checks.size(), " passed / ", failures.size(), " failed")
	for f in failures:
		print("ASSERT FAIL: ", f)
	quit(0 if failures.is_empty() else 1)

func _results_path() -> String:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--results-path" and i + 1 < args.size():
			var dir := args[i + 1]
			DirAccess.make_dir_recursive_absolute(dir)
			return dir.path_join("gs_direction_truth_results.json")
	return "/tmp/gs_direction_truth_results.json"

func _check(name: String, condition: bool) -> void:
	if condition:
		checks.append(name)
	else:
		failures.append(name)

# 直接驱动 _combo(current)：state.command 是 _decode 后的命令编码
# （1=circle, 2=triangle, 3=both, 4=square），current 是攻击家族 p
# （1=sweep, 2=ups, 3=vertical, 4=release）。
func _route(controller: HunterController, current: int, command: int, bits: int) -> int:
	controller.reset()
	controller.state.command = command
	controller.state.pressed = 0
	controller.state.held = bits
	controller._combo(current)
	return int(controller.state.sub)

func _run_combo_table(c: HunterController) -> void:
	# [current, command, bits, expected_sub, label]
	var rows := [
		[2, 2, LEFT, 25, "ups+triangle+LEFT(200000)->25"],
		[2, 2, 0, 21, "ups+triangle+neutral->21"],
		[1, 2, RIGHT, 24, "sweep+triangle+RIGHT(800000)->24"],
		[1, 2, 0, 22, "sweep+triangle+neutral->22"],
		[1, 3, LEFT, 12, "sweep+both+LEFT->12"],
		[1, 3, 0, 10, "sweep+both+neutral->10"],
		[3, 3, LEFT, 11, "vertical+both+LEFT->11"],
		[3, 3, 0, 9, "vertical+both+neutral->9"],
		[4, 3, LEFT, 11, "release+both+LEFT->11"],
		[4, 3, 0, 9, "release+both+neutral->9"],
		[2, 1, RIGHT, 8, "ups+circle+RIGHT->8"],
		[2, 1, 0, 6, "ups+circle+neutral->6"],
		[3, 1, RIGHT, 7, "vertical+circle+RIGHT->7"],
		[3, 1, 0, 5, "vertical+circle+neutral->5"],
		[4, 1, RIGHT, 7, "release+circle+RIGHT->7"],
		[4, 1, 0, 5, "release+circle+neutral->5"],
	]
	for row in rows:
		var got := _route(c, int(row[0]), int(row[1]), int(row[2]))
		_check(String(row[4]) + " (got %d)" % got, got == int(row[3]))

func _run_release_yaw(c: HunterController) -> void:
	# 09b9d7b8.c：level>0 时先判 0x800000 => target=yaw+0x1000；
	# 否则判 0x200000 => target=yaw-0x1000。
	c.reset()
	_check("force release26", c.force_action(1, 26))
	c.state.level = 2
	c.tick(0, 0, 0, RIGHT)
	_check("release RIGHT(800000) target +0x1000 (got %d)" % int(c.state.target), int(c.state.target) == 0x1000)

	c.reset()
	_check("force release26 b", c.force_action(1, 26))
	c.state.level = 2
	c.tick(0, 0, 0, LEFT)
	# 原机写 short；Godot 适配存 u16，-0x1000 归一化为 0xf000。
	_check("release LEFT(200000) target -0x1000/u16 (got %d)" % int(c.state.target),
		(int(c.state.target) & 65535) == 0xf000)
