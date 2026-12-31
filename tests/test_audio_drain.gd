extends "res://tests/test_case.gd"
## #964: a test that frees its scene mid-sound and then quits through tests/audio_drain.gd (every
## visual case's finish()) exits without leaking the sound's playback. The leak is only reported at
## process exit, so run tests/audio_drain_freed.gd in a headless child and fail on any error it prints.

func test_freed_scene_sound_is_drained_before_quit() -> void:
	var out := []
	var code := OS.execute(OS.get_executable_path(), ["--headless", "--path", ProjectSettings.globalize_path("res://"),
		"-s", "res://tests/audio_drain_freed.gd"], out, true)
	var log: String = "".join(out)
	assert_eq(code, 0, "audio_drain_freed.gd exit code")
	assert_true(log.contains("AUDIO DRAIN DONE") and not log.contains("AUDIO DRAIN FAIL"), "the cue played, then drained: " + log.right(400))
	assert_true(not log.contains("ERROR:") and not log.contains("leaked"), "no sound leaked at exit: " + log.right(400))
