extends "res://tests/test_case.gd"
## The rendered harness accepts engine output directories and catches leaked fixture data.

const Harness := preload("res://tests/visual/harness.gd")

func test_visual_guard_skips_only_engine_directories() -> void:
	var fixture := "user://test_visual_guard"
	var vulkan := fixture.path_join("vulkan")
	var engine_dirs := ["logs", "shader_cache", "vulkan"]
	for directory in engine_dirs:
		assert_eq(DirAccess.make_dir_recursive_absolute(fixture.path_join(directory)), OK, "create " + directory)
	assert_true(Harness.unexpected_user_data(fixture).is_empty(), "all three engine directories are allowed")

	var settings := fixture.path_join("settings.cfg")
	var replays := fixture.path_join("replays")
	assert_eq(DirAccess.remove_absolute(vulkan), OK, "remove the empty cache directory")
	assert_true(FileAccess.open(vulkan, FileAccess.WRITE) != null, "plant a file named vulkan")
	assert_true(FileAccess.open(settings, FileAccess.WRITE) != null, "plant a settings file")
	assert_eq(DirAccess.make_dir_absolute(replays), OK, "plant a replay directory")
	assert_eq(Harness.unexpected_user_data(fixture), PackedStringArray(["settings.cfg", "vulkan", "replays"]),
		"stray files and directories, including a file with a reserved name, are reported")

	for path in [settings, vulkan, replays, fixture.path_join("logs"), fixture.path_join("shader_cache"), fixture]:
		DirAccess.remove_absolute(path)

func test_isolated_runs_keep_user_data_in_the_temp_dir() -> void:
	# check.sh and perf.sh isolate user:// by pointing XDG_DATA_HOME (Linux) and APPDATA (Windows) at a
	# temp dir. Exporting only the Linux one let Windows runs overwrite the player's real saves (#580).
	var isolated := OS.get_environment("XDG_DATA_HOME").replace("\\", "/")
	if isolated.is_empty():
		return  # run alone (test.sh), nothing was isolated
	var user := OS.get_user_data_dir().replace("\\", "/")
	assert_true(user.begins_with(isolated.path_join("")),
		"user:// %s is outside the isolated XDG_DATA_HOME %s (on Windows, export APPDATA too)" % [user, isolated])

func test_harness_runs() -> void:
	assert_eq(1 + 1, 2, "math")
