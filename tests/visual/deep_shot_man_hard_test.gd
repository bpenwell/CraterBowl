extends "res://tests/visual/harness.gd"
## #772: Hard v Hard on the #756 7v7 Deep Shot against Cover 1. The forced throw checks the whole
## arc, so the QB finds a clear receiver instead of the man defender trailing on the go route.

const Fixture := preload("res://tests/flow/deep_shot_man_fixture.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	Fixture.lineup(game)
	game.ai.set_difficulty("hard")
	game._render()

	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	game._unhandled_key_input(key)
	check(game.world.phase == game.World.Phase.LIVE, "Space snaps 7v7 Deep Shot")
	var outcome := Fixture.pass_outcome(game)
	check(outcome.get("kind") == "catch", "Hard QB completes against Hard Cover 1 instead of throwing a pick: %s" % outcome)
	if not outcome.is_empty():
		game._render()
		game._render()
		var focus := Vector3(outcome.at.x, 0.8, -outcome.at.y)
		var camera := Camera3D.new()
		camera.fov = 45.0
		root.add_child(camera)
		camera.look_at_from_position(focus + Vector3(3.2, 2.8, -3.4), focus)
		camera.make_current()
		for frame in 18:
			await process_frame
		await capture("7v7-deep-shot-cover-1-hard-outcome")
		camera.queue_free()
		game.camera.make_current()
	finish()
