extends "res://tests/visual/harness.gd"
## #755: the same 7v7 Slants snap against Cover 3 before and after the bot pass change.

const Fixture := preload("res://tests/flow/bot_pass_fixture.gd")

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
	Fixture.slants_cover_three_lineup(game)
	game._render()
	for frame in 18:
		await process_frame
	await capture("7v7-slants-cover-3-lineup")

	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	game._unhandled_key_input(key)
	check(game.world.phase == game.World.Phase.LIVE, "Space snaps 7v7 Slants")
	var result := Fixture.first_possession(game)
	check(result.get("kind") == "catch" and result.athlete.team == game.world.offense_team,
		"the offense makes the catch against Cover 3")
	if not result.is_empty():
		await _capture_possession(game, result.athlete)
	finish()

func _capture_possession(game, athlete) -> void:
	game._render()
	game._render()
	var at := Vector3(athlete.position.x, 0.8, -athlete.position.y)
	var view = game.views[athlete.id]
	var forward: Vector3 = -view.global_basis.z.normalized()
	var side: Vector3 = view.global_basis.x.normalized()
	var camera := Camera3D.new()
	camera.fov = 45.0
	root.add_child(camera)
	camera.look_at_from_position(at + forward * 3.0 + side * 2.7 + Vector3.UP * 1.5, at)
	camera.make_current()
	for frame in 18:
		await process_frame
	await capture("7v7-slants-cover-3-first-possession")
	camera.queue_free()
	game.camera.make_current()
