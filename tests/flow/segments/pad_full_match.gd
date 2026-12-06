extends "res://tests/flow/segment.gd"
## #207: a pad-only player reaches the actions that were keyboard-only, through the real Launch
## pad layer (Godot's input queue) and main.gd's key handler. On 4th down RB + D-Up calls a
## timeout, RB + D-Right cycles the kick call (punt, field goal) and the pill names the chord,
## RB + D-Down holds the taunt wheel open and RB + D-Left the scoreboard. Plain D-Right is still
## the two-point key, not a kick call. Then the kick call rebound to P on the keyboard fires too.

const Controls := preload("res://src/ui/controls.gd")

var previous_scene: Node
var launch: Node
var saved_xlate: Dictionary
var timeouts := -1

func setup() -> void:
	main.opening_kickoff = false
	main.configure(7)
	main.auto_next = false
	main.pov_enabled = false
	main.series.start(0, 30.0)
	main.series.downs.down = 4
	main.set_controlled(main.my_id)
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main   # Launch translates pad input in the match scene
	launch = main.get_tree().root.get_node("Launch")
	saved_xlate = launch._xlate

func steps() -> Array:
	return [
		[3, func():
			timeouts = main.series.clock.timeouts[0]
			_chord(JOY_BUTTON_DPAD_UP)],
		[5, func():
			check(launch.pad_last, "the pad is the last device")
			check(main.series.clock.timeouts[0] == timeouts - 1, "RB + D-Up calls a timeout (%d -> %d)" % [timeouts, main.series.clock.timeouts[0]])
			check(main.world.kick_play == "", "no kick called yet")
			_chord(JOY_BUTTON_DPAD_RIGHT)],
		[7, func():
			check(main.world.kick_play == "punt", "RB + D-Right calls a punt (%s)" % main.world.kick_play)
			_chord(JOY_BUTTON_DPAD_RIGHT)],
		[9, func():
			check(main.world.kick_play == "fg", "RB + D-Right again: field goal (%s)" % main.world.kick_play)
			_button(JOY_BUTTON_DPAD_RIGHT, true); _button(JOY_BUTTON_DPAD_RIGHT, false)],
		[11, func():
			check(main.world.kick_play == "fg", "plain D-Right (the two-point key) leaves the kick call alone")],
		[16, func():
			var pill: String = main.pres.overlay.status_l.text
			check(pill == "FIELD GOAL  ·  PRESS RB+D-RIGHT TO CHANGE", "the pill names the pad chord: %s" % pill)
			_button(JOY_BUTTON_RIGHT_SHOULDER, true); _button(JOY_BUTTON_DPAD_DOWN, true)],
		[18, func():
			check(main.taunt_wheel.open, "RB + D-Down holds the taunt wheel open")
			_button(JOY_BUTTON_RIGHT_SHOULDER, false); _button(JOY_BUTTON_DPAD_DOWN, false)],
		[20, func():
			check(not main.taunt_wheel.open, "releasing D-Down closes the wheel (a tap repeats the last taunt)")
			_button(JOY_BUTTON_RIGHT_SHOULDER, true); _button(JOY_BUTTON_DPAD_LEFT, true)],
		[22, func():
			check(main.scoreboard_held, "RB + D-Left holds the scoreboard")
			_button(JOY_BUTTON_DPAD_LEFT, false); _button(JOY_BUTTON_RIGHT_SHOULDER, false)],
		[24, func():
			check(not main.scoreboard_held, "releasing D-Left hides it")
			launch._xlate = Controls.translation(Controls.rebind({}, "kick_call", KEY_P))   # in memory only
			_send_key(KEY_P)],
		[26, func():
			check(main.world.kick_play == "", "kick call rebound to P: P cycles fg -> none (%s)" % main.world.kick_play)
			_send_key(KEY_K)],
		[28, _finish],
	]

func _finish() -> void:
	check(main.world.kick_play == "", "K is free once the kick call moved to P (%s)" % main.world.kick_play)
	launch._xlate = saved_xlate
	launch.pad_last = false
	main.get_tree().current_scene = previous_scene

## RB held while the d-pad button is tapped: the RB chord (Controls.PAD_CHORDS).
func _chord(button: JoyButton) -> void:
	_button(JOY_BUTTON_RIGHT_SHOULDER, true)
	_button(button, true)
	_button(button, false)
	_button(JOY_BUTTON_RIGHT_SHOULDER, false)

func _button(button: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _send_key(code: int) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
