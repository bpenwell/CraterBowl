extends "res://tests/visual/harness.gd"
## #613: capture the first possession after the bot reads 5v5 Deep Shot.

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
	Fixture.deep_shot_lineup(game)
	game.set_physics_process(false)
	game._render()
	await capture("5v5-deep-shot-lineup")
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	game._unhandled_key_input(key)
	check(game.world.phase == game.World.Phase.LIVE, "Space snaps 5v5 Deep Shot")
	var result := Fixture.first_possession(game)
	check(result.get("kind") == "catch" and result.athlete.team == game.world.offense_team,
		"the offense takes possession of the pass")
	if result.is_empty():
		finish()
		return
	game._render()
	game._render()
	var athlete = result.athlete
	var camera := Camera3D.new()
	camera.fov = 45.0
	root.add_child(camera)
	var at := Vector3(athlete.position.x, 0.8, -athlete.position.y)
	for i in 18:
		await process_frame
	var view = game.views[athlete.id]
	var facing: Vector3 = -view.global_basis.z.normalized()
	var side: Vector3 = view.global_basis.x.normalized()
	camera.look_at_from_position(at + facing * 3.0 + side * 2.7 + Vector3.UP * 1.5, at)
	camera.make_current()
	await capture("5v5-deep-shot-first-possession")
	finish()
