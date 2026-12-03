extends "res://tests/test_case.gd"

## #501: `-- --replay=FILE` with a file that won't load exits non-zero, saying why, instead of
## starting a normal match. Runs the real launch in a headless child; `--quit-after` bounds it
## if it wrongly carries on into a match (that exit would be 0). The menu path (back to the menu
## with the reason): tests/visual/replay_load_failed_test.gd.
func test_cli_replay_that_fails_to_load_exits_non_zero() -> void:
	var missing := ProjectSettings.globalize_path("user://test_replay_launch_missing.replay")
	var out := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--quit-after", "600", "--", "--replay=" + missing], out, true)
	var log: String = "".join(out)
	assert_eq(code, 1, "exit code for an unreadable replay")
	assert_true(log.contains("REPLAY load failed: %s: Couldn't open the replay" % missing), "prints why: " + log.right(400))
