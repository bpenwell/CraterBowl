extends SceneTree
## #964: quit right after freeing a scene that is still playing a sound, as a visual case does when
## it frees the main scene during the touchdown cue (replay_fall_test). Run headless by
## tests/test_audio_drain.gd, which fails on any engine error in this script's output: freeing the
## player only stops its playback, the audio server drops it a few buffers later, and Godot 4.3
## leaked it at exit ("1 resources still in use at exit") when audio_drain.gd couldn't see it.
## The same two calls as tests/visual/harness.gd: watch() at startup, quiet() before quit().
const AudioDrain := preload("res://tests/audio_drain.gd")

func _initialize() -> void:
	AudioDrain.watch(self)
	_run.call_deferred()

func _run() -> void:
	var scene := Node.new()
	var cue := AudioStreamPlayer.new()
	cue.stream = preload("res://assets/sfx/touchdown.wav")   # 1.8 s: still playing below
	scene.add_child(cue)
	root.add_child(scene)
	cue.play()
	await process_frame
	await process_frame
	print("AUDIO DRAIN %s: the cue plays as its scene is freed" % ("OK" if cue.playing else "FAIL"))
	scene.free()
	await AudioDrain.quiet(self)
	print("AUDIO DRAIN DONE")
	quit()
