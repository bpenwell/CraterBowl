extends "res://tests/flow/segment.gd"
## #861: real keyboard, mouse and gamepad paths through the shared wheel. #892: LB + Back lets go of Low.

var previous_scene: Node

func setup() -> void:
	main.configure(7)
	main.series.start(0, 35.0)
	main.set_controlled(main.my_id)
	main.play_picker_open = false
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main

func steps() -> Array:
	return [[2, _keyboard], [8, _open_pad], [10, _aim_pad], [31, _release_pad], [33, _finish]]

func _keyboard() -> void:
	flow._key(KEY_U)
	check(main.taunt_wheel.is_quick_chat(), "U opens the team wheel")
	flow._key(KEY_U, false)
	check(not main.taunt_wheel.open and main.quick_chat.line.text.is_empty(), "releasing in the center cancels")
	flow._key(KEY_U)
	flow._mouse(Vector2(0.0, -80.0))
	flow._key(KEY_U, false)
	check(main.quick_chat.line.text.ends_with("Hot route!"), "the QB's keyboard call appears")
	flow._key(KEY_X)
	check(main.taunt_wheel.open and not main.taunt_wheel.is_quick_chat() and main.taunt_wheel.ids.size() == 8,
		"X still opens eight cosmetic taunts")
	main.taunt_wheel.close()

func _open_pad() -> void:
	main.quick_chat.on_configure()
	_button(JOY_BUTTON_LEFT_SHOULDER, true)
	_button(JOY_BUTTON_BACK, true)

func _aim_pad() -> void:
	check(main.taunt_wheel.is_quick_chat(), "LB + Back opens the team wheel")
	check(not Input.is_key_pressed(KEY_C), "and doesn't hold LB's Low (#892)")
	_axis(1.0)

func _release_pad() -> void:
	check(main.taunt_wheel.highlighted() == "nice_catch", "right-stick motion selects Nice catch")
	_button(JOY_BUTTON_BACK, false)
	_button(JOY_BUTTON_LEFT_SHOULDER, false)
	_axis(0.0)

func _finish() -> void:
	check(not main.taunt_wheel.open and main.quick_chat.line.text.ends_with("Nice catch!"),
		"releasing Back sends the selected callout")
	main.get_tree().current_scene = previous_scene
	main.get_node("/root/Launch").pad_last = false

func _axis(value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_RIGHT_X
	event.axis_value = value
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _button(button: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
