extends RefCounted
## A local Classic pass with nobody else in the catch lane. Shared by the
## real-input flow and the rendered reach pose.

const Athlete := preload("res://src/sim/athlete.gd")
const T := preload("res://src/sim/tuning.gd")

static func setup(game) -> Athlete:
	game.opening_kickoff = false
	game.configure(3)
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 25.0)
	var world = game.world
	for player in world.athletes:
		player.position = Vector2(6.0, 18.0 + 3.0 * player.id)
	var receiver: Athlete = world.find_role(0, Athlete.Role.WR)
	receiver.position = Vector2(24, 38)
	world.get_athlete(game.my_id).position = Vector2(24, 17)
	world.start_live_with(game.my_id)
	game.aim_point = receiver.position
	return receiver

static func place_pass(world, receiver: Athlete, gap: float) -> void:
	world.ball.position = Vector3(receiver.position.x + gap, receiver.position.y, T.CATCH_HEIGHT)
	world.ball.velocity = Vector3(0.0, 1.0, 0.0)

static func mouse(held: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = held
	Input.parse_input_event(event)
	Input.flush_buffered_events()

static func trigger(value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_TRIGGER_RIGHT
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()
