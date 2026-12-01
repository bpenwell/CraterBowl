extends "res://tests/test_case.gd"
## #404: Gamepad state is idempotent across repeated trigger and button events.
## #517: LT is Grab now (it used to be a second sprint); L3 still sprints and LB holds Low.

const Controls := preload("res://src/ui/controls.gd")

class MatchLaunch extends "res://src/ui/launch.gd":
	func in_game() -> bool:
		return true

func test_duplicate_pad_samples_keep_grab_held_once() -> void:
	var launch := MatchLaunch.new()
	var grab_key: int = Controls.PAD_ONLY_KEYS["grab"]
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_LEFT
	trigger.axis_value = 0.9
	_send(launch, trigger)
	_send(launch, trigger)
	assert_true(Input.is_key_pressed(grab_key), "repeated LT press keeps Grab held")
	assert_true(not Input.is_key_pressed(KEY_SHIFT), "LT no longer sprints")
	trigger.axis_value = 0.0
	_send(launch, trigger)
	_send(launch, trigger)
	assert_true(not Input.is_key_pressed(grab_key), "Grab releases with LT")
	launch.free()

func test_l3_sprints_and_lb_holds_low() -> void:
	var launch := MatchLaunch.new()
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_LEFT_STICK
	button.pressed = true
	_send(launch, button)
	assert_true(Input.is_key_pressed(KEY_SHIFT), "L3 sprints")
	button.pressed = false
	_send(launch, button)
	assert_true(not Input.is_key_pressed(KEY_SHIFT), "sprint releases with L3")
	var lb := InputEventJoypadButton.new()
	lb.button_index = JOY_BUTTON_LEFT_SHOULDER
	lb.pressed = true
	_send(launch, lb)
	assert_true(Input.is_key_pressed(KEY_C), "LB holds Low (C)")
	lb.pressed = false
	_send(launch, lb)
	assert_true(not Input.is_key_pressed(KEY_C), "Low releases with LB")
	launch.free()

func _send(launch: MatchLaunch, event: InputEvent) -> void:
	launch._input(event)
	Input.flush_buffered_events()
