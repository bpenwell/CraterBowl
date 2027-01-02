extends "res://tests/visual/harness.gd"
## #824: after moving Move Right to U, the old D key leaves the athlete at the spot.
## The rebound key moves the athlete through normal match physics.

const Controls := preload("res://src/ui/controls.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(3)
	game.pov_enabled = false
	game.auto_next = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 30.0)
	game.world.start_live_with(game.my_id)
	var athlete = game.world.get_athlete(game.my_id)
	var start: Vector2 = athlete.position
	var camera := Camera3D.new()
	root.add_child(camera)
	var spot := Vector3(start.x + 2.0, 0.0, -start.y)
	camera.global_position = spot + Vector3(0.0, 7.0, 10.0)
	camera.look_at(spot)
	camera.make_current()
	var launch := root.get_node("Launch")
	launch._xlate = Controls.translation({"move_right": KEY_U})

	_key(KEY_D, true)
	for frame in 22:
		await physics_frame
	check(athlete.position.distance_to(start) < 0.02, "the old D key leaves the athlete on the spot")
	await capture("rebound-move-old-key")
	_key(KEY_D, false)

	var before_rebound: Vector2 = athlete.position
	_key(KEY_U, true)
	for frame in 22:
		await physics_frame
	check(athlete.position.x > before_rebound.x + 1.0, "the new U key moves the athlete right")
	await capture("rebound-move-bound-key")
	_key(KEY_U, false)
	finish()

func _key(code: Key, held: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = held
	Input.parse_input_event(event)
	Input.flush_buffered_events()
