extends "res://tests/test_case.gd"
## #852: an unloadable segment earns a failed check and discovery still queues valid segments.

const FlowSegments := preload("res://tests/flow/segments.gd")

class FlowProbe:
	var main := {}
	var failures: Array[String] = []

	func check(ok: bool, message: String) -> void:
		if not ok:
			failures.append(message)

func test_selected_parse_error_exits_nonzero_and_names_the_file() -> void:
	var directory := "user://test_flow_segment_parse_error"
	DirAccess.make_dir_recursive_absolute(directory)
	var path := directory.path_join("broken.gd")
	FileAccess.open(path, FileAccess.WRITE).store_string("extends RefCounted\nfunc broken(\n")

	var output := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--quit-after", "120", "-s", "res://tests/flow/segment_load_probe.gd", "--", directory, "--segment=broken"], output, true)
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(directory)

	var log := "".join(output)
	assert_eq(code, 1, "selected parse error exits nonzero")
	assert_true(log.contains("FLOW FAIL could not load flow segment " + path), "failed check names the broken script")

func test_incompatible_segment_is_reported_and_the_next_segment_is_queued() -> void:
	var directory := "user://test_flow_segment_loading"
	DirAccess.make_dir_recursive_absolute(directory)
	var bad := directory.path_join("incompatible.gd")
	var good := directory.path_join("valid.gd")
	FileAccess.open(bad, FileAccess.WRITE).store_string("extends RefCounted\n")
	FileAccess.open(good, FileAccess.WRITE).store_string(
		"extends \"res://tests/flow/segment.gd\"\nfunc steps() -> Array:\n\treturn [[1, func(): pass]]\n")

	var flow := FlowProbe.new()
	var steps: Array = []
	FlowSegments.append(flow, steps, directory)
	DirAccess.remove_absolute(bad)
	DirAccess.remove_absolute(good)
	DirAccess.remove_absolute(directory)

	assert_eq(flow.failures.size(), 1, "only the incompatible segment fails")
	assert_true(flow.failures.any(func(message): return message.contains(bad)), "failure names the segment path")
	assert_eq(steps.size(), 2, "the valid segment's setup and action are queued")
