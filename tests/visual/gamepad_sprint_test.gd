extends "res://tests/visual/harness.gd"
## #404: L3 sprints on the pad. #517: LT is Grab (it used to be a second sprint), and holding
## it puts the controlled lineman in the grab stance (Crouch_Idle, no Idle_Shield arm, #427).

const Athlete := preload("res://src/sim/athlete.gd")

var game

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(404)
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.auto_replay = false
	game.opening_kickoff = false
	game.ai.defense_enabled = false
	game.pov_enabled = false
	game.series.start(0, 40.0)
	game.set_controlled(game.my_id)
	await _frames(3)
	var snap := InputEventKey.new()
	snap.keycode = KEY_SPACE
	snap.pressed = true
	game._unhandled_key_input(snap)
	await _frames(26)
	_axis(JOY_AXIS_LEFT_Y, -1.0)
	_l3(true)
	await _frames(3)
	var runner = game.world.get_athlete(game.controlled_id)
	check(runner.last_sprinting, "L3 sprints")
	_l3(false)
	_axis(JOY_AXIS_LEFT_Y, 0.0)
	# Take a lineman who isn't carrying the ball and hold LT.
	var lineman = null
	for a in game.world.athletes:
		if a.team == game.world.offense_team and (a.role == Athlete.Role.OL or a.role == Athlete.Role.C) \
				and not game.world.ball.is_held_by(a.id):
			lineman = a
			break
	check(lineman != null, "found a lineman")
	if lineman == null:
		finish()
		return
	game.set_controlled(lineman.id)
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.9)
	await _frames(6)
	check(lineman.blocking, "LT holds Grab: the lineman is grabbing")
	check(not lineman.last_sprinting, "LT doesn't sprint any more")
	var view = game.views[lineman.id]
	check(view._cur != "u2/Idle_Shield", "no Idle_Shield arm while grabbing (%s)" % view._cur)
	var at: Vector3 = view.target_position()
	game.set_physics_process(false)
	game.set_process(false)
	game.camera.fov = 46.0
	game.camera.look_at_from_position(at + Vector3(-5, 3, 4), at + Vector3(0, 0.8, 0), Vector3.UP)
	await capture("lt-grab-stance")
	_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
	finish()

func _frames(count: int) -> void:
	for frame in count:
		await physics_frame

func _axis(axis: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = axis
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _l3(down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_LEFT_STICK
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
