extends RefCounted

static func directory() -> String:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size()):
		if args[i] == "--results-path":
			return args[i + 1] if i + 1 < args.size() else ""
		if args[i].begins_with("--results-path="):
			return args[i].trim_prefix("--results-path=")
	return "res://tests"

static func write(filename: String, report: Dictionary, legacy_count := false) -> bool:
	var dir := directory()
	if dir.is_empty() or DirAccess.make_dir_recursive_absolute(dir) != OK:
		push_error("Invalid results directory: " + dir)
		return false
	# Keep the original integer failures field in the two legacy default files.
	if legacy_count and dir == "res://tests":
		report = report.duplicate()
		report.failures = report.failures.size()
	var path := dir.path_join(filename)
	var output := FileAccess.open(path, FileAccess.WRITE)
	if not output or not output.store_string(JSON.stringify(report, "\t") + "\n"):
		push_error("Cannot write results: " + path)
		return false
	output.close()
	return true
