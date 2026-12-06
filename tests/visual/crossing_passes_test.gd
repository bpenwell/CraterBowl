extends "res://tests/visual/harness.gd"
## #614: first possession on 3v3 Mesh and Slants against Cover 2.

const Fixture := preload("res://tests/flow/crossing_pass_fixture.gd")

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
	for play in Fixture.PLAYS:
		Fixture.lineup(game, play)
		game._render()
		if play == "Mesh":
			await capture("3v3-mesh-lineup")
		await _capture_pass(game, play)
	finish()

func _capture_pass(game, play: String) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	game._unhandled_key_input(key)
	check(game.world.phase == game.World.Phase.LIVE, "Space snaps 3v3 %s" % play)
	var result := Fixture.first_possession(game)
	check(result.get("kind") == "catch" and result.athlete.team == game.world.offense_team,
		"the offense catches the %s pass against Cover 2" % play)
	if result.is_empty():
		return
	game._render()
	game._render()
	for i in 18:
		await process_frame
	var athlete = result.athlete
	var at := Vector3(athlete.position.x, 0.8, -athlete.position.y)
	var view = game.views[athlete.id]
	var facing: Vector3 = -view.global_basis.z.normalized()
	var side: Vector3 = view.global_basis.x.normalized()
	var camera := Camera3D.new()
	camera.fov = 45.0
	root.add_child(camera)
	camera.look_at_from_position(at + facing * 3.0 + side * 2.7 + Vector3.UP * 1.5, at)
	camera.make_current()
	await capture("3v3-%s-first-possession" % play.to_lower())
	camera.queue_free()
	game.camera.make_current()
