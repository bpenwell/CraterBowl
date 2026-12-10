extends "res://tests/visual/harness.gd"
## #614, #761: first possession on 3v3 Mesh and Slants against Cover 2 and Cover 1.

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
	for coverage in ["cover_2", "cover_1"]:
		for play in Fixture.PLAYS:
			await _scenario(game, play, coverage)
	finish()

func _scenario(game, play: String, coverage: String) -> void:
	Fixture.lineup(game, play, coverage)
	# The fixture starts a fresh down inside the same scene. Clear the previous
	# down's banner and scorebug history before rendering the new lineup.
	game.pres.overlay.banner_t = 0.0
	game.pres.overlay._prev.clear()
	game._render()
	var name := "3v3-%s" % play.to_lower()
	if coverage == "cover_1":
		name += "-cover-1"
	if play == "Mesh" and coverage == "cover_2":
		await capture(name + "-lineup")
	await _capture_pass(game, play, coverage, name)

func _capture_pass(game, play: String, coverage: String, name: String) -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	game._unhandled_key_input(key)
	check(game.world.phase == game.World.Phase.LIVE, "Space snaps 3v3 %s" % play)
	var result := Fixture.first_possession(game)
	check(result.get("kind") == "catch" and result.athlete.team == game.world.offense_team,
		"the offense catches %s against %s" % [play, coverage.replace("_", " ").capitalize()])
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
	await capture(name + "-first-possession")
	camera.queue_free()
	game.camera.make_current()
