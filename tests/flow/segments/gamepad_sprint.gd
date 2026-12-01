extends "res://tests/flow/segment.gd"
## #404: L3 sprints on the pad. #517: LT is Grab now (it was a second sprint): it never touches
## sprint, and a controlled lineman holding it grabs (the sim `block` input) through the real
## Launch pad layer and main.gd's input read.

const Controls := preload("res://src/ui/controls.gd")

var previous_scene: Node
var lineman = null

func setup() -> void:
	main.configure(7)
	main.pov_enabled = false
	main.opening_kickoff = false
	main.ai.defense_enabled = false
	main.series.start(0, 40.0)
	main.set_controlled(main.my_id)
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main   # Launch translates gamepad input in the match scene

func steps() -> Array:
	return [
		[3, func(): flow._key(KEY_SPACE)],
		[29, func(): _axis(JOY_AXIS_LEFT_Y, -1.0); _l3(true)],
		[31, func(): _check_sprint(true, "L3 starts sprint")],
		[33, func(): _axis(JOY_AXIS_TRIGGER_LEFT, 0.9)],
		[35, func():
			_check_sprint(true, "LT leaves sprint alone")
			check(Input.is_key_pressed(Controls.PAD_ONLY_KEYS["grab"]), "LT holds the Grab key")],
		[37, func(): _l3(false)],
		[39, func(): _check_sprint(false, "releasing L3 ends sprint: LT is no sprint any more")],
		[41, func():
			_axis(JOY_AXIS_TRIGGER_LEFT, 0.0)
			_axis(JOY_AXIS_LEFT_Y, 0.0)
			lineman = main.world.find_role(main.world.offense_team, main.Athlete.Role.C)
			check(lineman != null and not main.world.ball.is_held_by(lineman.id), "a center to control")
			main.set_controlled(lineman.id)],
		[43, func(): _axis(JOY_AXIS_TRIGGER_LEFT, 0.9)],
		[47, func(): check(lineman != null and lineman.blocking, "LT grabs with the lineman")],
		[49, func(): _axis(JOY_AXIS_TRIGGER_LEFT, 0.0)],
		[53, _finish],
	]

func _check_sprint(expected: bool, message: String) -> void:
	var athlete = main.world.get_athlete(main.controlled_id)
	check(athlete.last_sprinting == expected, message)

func _finish() -> void:
	check(lineman != null and not lineman.blocking, "releasing LT lets go")
	main.set_controlled(main.my_id)
	main.get_tree().current_scene = previous_scene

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
