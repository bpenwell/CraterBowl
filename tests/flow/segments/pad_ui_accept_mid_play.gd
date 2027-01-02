extends "res://tests/flow/segment.gd"
## #1007: a pad's A and B are ui_accept / ui_cancel so menus take them, but mid-play they stay the
## snap and the tackle only. A control that still has focus in the match (a HUD button someone
## clicked) isn't pressed by the A that snaps the ball; with the Esc menu open, A presses its
## focused Resume.

var previous_scene: Node
var button: Button
var presses := 0

func setup() -> void:
	main.configure(7)
	main.pov_enabled = false
	main.opening_kickoff = false
	main.ai.defense_enabled = false
	main.series.start(0, 40.0)
	main.set_controlled(main.my_id)
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main   # Launch translates gamepad input in the match scene
	button = Button.new()
	button.text = "FOCUSED"
	button.pressed.connect(func(): presses += 1)
	main.add_child(button)

func steps() -> Array:
	return [
		[3, func(): button.grab_focus(); _a(true)],
		[5, func(): _a(false)],
		[7, func():
			check(main.world.phase != main.World.Phase.PRESNAP, "pad A snaps the ball mid-play")
			check(presses == 0, "the focused control isn't pressed by that A (%d)" % presses)
			_launch().open_overlay()],
		[9, func(): _a(true)],
		[11, func(): _a(false)],
		[13, func():
			check(_launch()._overlay == null and not main.get_tree().paused, "with the Esc menu open, A presses its focused Resume")
			button.queue_free()
			main.get_tree().current_scene = previous_scene],
	]

func _launch() -> Node:
	return main.get_tree().root.get_node("Launch")

func _a(down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_A
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
