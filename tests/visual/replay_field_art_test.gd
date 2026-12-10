extends "res://tests/visual/harness.gd"
## #624: compare the previous play's field line with the next live pre-snap view.

const Driver := preload("res://tests/flow/replay_field_driver.gd")
const Tick := preload("res://src/sim/tick.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	Driver.setup(game)
	game.set_physics_process(false)
	_press(game, KEY_SPACE)
	check(game.world.phase == game.World.Phase.LIVE, "Space starts the play to record")
	for i in 32:
		game._physics_process(Tick.DT)
	Driver.next_presnap(game)

	var camera := Camera3D.new()
	root.add_child(camera)
	var focus := Vector3(game.field.width * 0.5, 0.0, -45.0)
	camera.look_at_from_position(focus + Vector3(25, 23, 18), focus)
	camera.make_current()
	for i in 2:
		await process_frame
	check(Driver.live_art_visible(game), "the live pre-snap displays its field art")

	_press(game, KEY_V)
	check(game.replay_active, "V opens the previous play")
	game.replay.paused = true
	game._render_replay()
	game._render_replay()
	for i in 12:
		await process_frame
	check(game.los_marker.visible and is_equal_approx(-game.los_marker.position.z, Driver.RECORDED_LOS),
		"the replay shows the recorded line of scrimmage")
	check(Driver.replay_art_hidden(game), "the next play's field art is hidden")
	await capture("replay-recorded-line")

	game.replay.last_play().erase("los")
	for i in 2:
		await process_frame
	check(not game.los_marker.visible, "a legacy recording without a line hides the marker")
	await capture("replay-missing-line")

	_press(game, KEY_V)
	game._render()
	game._render()
	for i in 12:
		await process_frame
	check(not game.replay_active and is_equal_approx(-game.los_marker.position.z, Driver.LIVE_LOS),
		"V restores the live line")
	check(Driver.live_art_visible(game), "and the live field art")
	await capture("replay-return-to-live-field")
	finish()

func _press(game, key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	game._unhandled_key_input(event)
