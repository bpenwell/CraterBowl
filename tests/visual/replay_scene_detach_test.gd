extends "res://tests/visual/harness.gd"
## #723: opening a saved replay replaces the roster while its stumble simulator is active.

const Quality := preload("res://src/game/art/quality.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	Quality.set_level("high")
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(3)
	game.auto_next = false
	game.auto_replay = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	game.set_controlled(game.my_id)
	_key(game, KEY_SPACE)
	for tick in 16:
		await physics_frame
	await capture("live-field-before-viewer")
	var path := "user://test_replay_scene_detach.replay"
	check(game.replay.frames.size() > 1 and game.replay.save(path), "record the outgoing field")
	var outgoing = game.views[game.my_id]
	var ragdoll = outgoing.stumble_rag
	ragdoll.start()
	check(ragdoll.running and physics_frame.is_connected(ragdoll._cap), "the outgoing athlete has an active stumble callback")
	check(game.open_replay(path) == "", "opening the saved clip replaces the roster")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	check(not outgoing.is_inside_tree() and not ragdoll.running and not physics_frame.is_connected(ragdoll._cap),
		"the old roster releases its callback before the next physics frame")
	_key(game, KEY_SPACE)
	_key(game, KEY_PERIOD)
	for tick in 6:
		await physics_frame
	check(game.replay_viewer and game.replay.paused and is_equal_approx(game.replay.time, 1.0),
		"the saved viewer is paused on its second frame")
	game._replay_cam_cut = true
	await capture("saved-replay-after-roster-replacement")
	finish()

func _key(game, code: Key) -> void:
	var input := InputEventKey.new()
	input.keycode = code
	input.pressed = true
	game._unhandled_key_input(input)
