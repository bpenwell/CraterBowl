extends "res://tests/flow/segment.gd"
## #697: a pad-only QB runs #91's clock plays through the real Launch pad layer (Godot's input
## queue) and main.gd's key handler. Late in Q2 the prompt names the LB chords; LB + D-Left spikes
## (2nd down at the same spot, the clock stopped) and LB + D-Right kneels (3rd down 1 yd back, the
## clock runs between plays). D-Up is the next play. No keyboard event at all.

const LEFT := 40.0

var previous_scene: Node
var launch: Node

func setup() -> void:
	main.opening_kickoff = false
	main.configure(7)
	main.auto_next = false
	main.pov_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 40.0)
	main.series.clock.quarter = 2
	main.series.clock.remaining = LEFT
	main.set_controlled(main.my_id)
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main   # Launch translates pad input in the match scene
	launch = main.get_tree().root.get_node("Launch")

func steps() -> Array:
	return [
		[2, func(): _tap(JOY_BUTTON_LEFT_SHOULDER)],   # a pad press: hints name pad inputs (#309)
		[10, func():
			check(launch.pad_last, "the pad is the last device")
			var status: String = main.pres.overlay.status_l.text
			check(status == "LB+D-LEFT SPIKE  ·  LB+D-RIGHT KNEEL", "the QB's late-half prompt names the pad chords (%s)" % status)
			_chord(JOY_BUTTON_DPAD_LEFT)],
		[12, func():
			check(main.world.phase == main.World.Phase.DEAD and main.series.last_result.get("type", "") == "incomplete",
				"LB + D-Left spikes: an incompletion at once")
			_tap(JOY_BUTTON_DPAD_UP)],
		[14, func():
			var s = main.series
			check(s.downs.down == 2 and s.downs.los == 40.0, "spike: 2nd down at the same spot (%d at %.1f)" % [s.downs.down, s.downs.los])
			check(not s.clock.running_between_plays and s.clock.remaining == LEFT, "spike: the clock stopped, no time off")],
		[30, func():
			check(main.series.clock.remaining == LEFT, "the clock stays stopped before the next snap")
			_chord(JOY_BUTTON_DPAD_RIGHT)],
		[32, func():
			check(main.world.phase == main.World.Phase.DEAD, "LB + D-Right kneels: the play is over at once")
			check(main.series.clock.running_between_plays, "kneel: the clock keeps running")
			_tap(JOY_BUTTON_DPAD_UP)],
		[34, func():
			var s = main.series
			check(s.downs.down == 3 and s.downs.los == 39.0, "kneel: 3rd down, 1 yd back (%d at %.1f)" % [s.downs.down, s.downs.los])],
		[94, func():
			check(main.series.clock.remaining < LEFT - 0.9, "the clock ran between plays (%.2f)" % main.series.clock.remaining)
			launch.pad_last = false
			main.get_tree().current_scene = previous_scene],
	]

## LB held while the d-pad button is tapped: the LB chord (Controls.PAD_CHORDS).
func _chord(button: JoyButton) -> void:
	_button(JOY_BUTTON_LEFT_SHOULDER, true)
	_tap(button)
	_button(JOY_BUTTON_LEFT_SHOULDER, false)

func _tap(button: JoyButton) -> void:
	_button(button, true)
	_button(button, false)

func _button(button: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
