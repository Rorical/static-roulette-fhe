extends SceneTree
## Runs every `test_*` method of every `*_test.gd` script in this directory.
## Exits with status 1 if any test fails.
##
##   godot --headless --path . --script res://tests/run_tests.gd

const TEST_DIRECTORY := "res://tests"


## A script error aborts the function it happens in without telling the
## caller, so a broken test would pass silently unless errors are counted.
class ErrorCounter:
	extends Logger

	var count := 0

	func _log_error(
		_function: String, _file: String, _line: int, _code: String, _rationale: String,
		_editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]
	) -> void:
		count += 1


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var error_counter := ErrorCounter.new()
	OS.add_logger(error_counter)

	var test_count := 0
	var failed_count := 0
	for file_name in DirAccess.get_files_at(TEST_DIRECTORY):
		if not file_name.ends_with("_test.gd"):
			continue
		var script: GDScript = load(TEST_DIRECTORY.path_join(file_name))
		if script == null or not script.can_instantiate():
			test_count += 1
			failed_count += 1
			print("FAILED %s could not load test script" % file_name)
			continue
		for method in script.get_script_method_list():
			var method_name: String = method.name
			if not method_name.begins_with("test_"):
				continue
			test_count += 1
			var test_case: RefCounted = script.new()
			var errors_before := error_counter.count
			await test_case.call(method_name)
			var failures: PackedStringArray = test_case.failures
			if error_counter.count > errors_before:
				failures.append("raised a script error")
			if failures.is_empty():
				continue
			failed_count += 1
			print("FAILED %s %s" % [file_name, method_name])
			for failure in failures:
				print("    ", failure)

	print("%d tests, %d failed" % [test_count, failed_count])
	quit(1 if failed_count > 0 else 0)
