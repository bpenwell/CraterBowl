extends "res://tests/visual/harness.gd"
## #566: pause on the live left-spin and dash keys after playing them back from a recording.

const Tick := preload("res://src/sim/tick.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.auto_replay = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 35.0)
	var athlete = game.world.find_role(0, game.Athlete.Role.QB)
	athlete.position += Vector2(12.0, -5.0)   # keep linemen from blocking the close camera
	game.set_controlled(athlete.id)
	game.world.start_live_with(athlete.id)
	for i in 2:
		game._physics_process(Tick.DT)
	var idle_frame: float = game.replay.frames.size() - 1
	_press(game, KEY_Q)
	for i in 8:
		game._physics_process(Tick.DT)
	var spin_frame: float = game.replay.frames.size() - 1
	for i in 16:
		game._physics_process(Tick.DT)
	athlete.move_charge = 1.0
	_press(game, KEY_R)
	for i in 6:
		game._physics_process(Tick.DT)
	var dash_frame: float = game.replay.frames.size() - 1
	for i in 14:
		game._physics_process(Tick.DT)
	game.world._whistle("out_of_bounds", {"carrier": athlete.id, "team": athlete.team, "spot": athlete.position})
	_press(game, KEY_V)
	check(game.replay_active, "V opened the recorded spin and dash")
	game.replay.paused = true
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.fov = 40.0
	var view = game.views[athlete.id]

	await _show_frame(game, view, camera, spin_frame)
	check(view.body.rotation.y > 0.3, "the paused left spin shows a body turn")
	await capture("replay-left-spin-pose")

	await _show_frame(game, view, camera, dash_frame)
	check(view.body.rotation.x < -0.2, "the paused dash shows the forward lean")
	await capture("replay-dash-lean-pose")

	await _show_frame(game, view, camera, idle_frame)
	check(is_zero_approx(view.body.rotation.x) and is_zero_approx(view.body.rotation.y),
		"seeking to a frame without a move clears the pose")
	await capture("replay-neutral-pose")
	finish()

func _show_frame(game, view, camera: Camera3D, frame: float) -> void:
	game.replay.time = frame
	game._render_replay()
	game._render_replay()
	var focus: Vector3 = view.target_position() + Vector3.UP * 1.0
	camera.look_at_from_position(focus + Vector3(3.4, 0.85, -2.8), focus)
	camera.make_current()
	for i in 24:
		await process_frame

func _press(game, key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	game._unhandled_key_input(event)
