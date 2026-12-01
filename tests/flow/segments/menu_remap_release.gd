extends "res://tests/flow/segment.gd"
## #476: a remapped key (or gamepad sprint) released while the Esc menu is open still releases
## its action, and presses made in the menu never reach the match. Real events go through
## Godot's input queue, so Launch._input does the remapping. Sprint is bound to K in memory
## only (Launch._xlate); the settings file is never written.

const Controls := preload("res://src/ui/controls.gd")

var previous_scene: Node
var launch: Node
var saved_xlate: Dictionary

func setup() -> void:
	main.configure(7)
	main.pov_enabled = false
	main.opening_kickoff = false
	main.ai.defense_enabled = false
	main.series.start(0, 40.0)
	main.set_controlled(main.my_id)
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main   # Launch only remaps inside the match scene
	launch = main.get_tree().root.get_node("Launch")
	saved_xlate = launch._xlate
	launch._xlate = Controls.translation({"sprint": KEY_K})

func steps() -> Array:
	return [
		[3, func(): flow._key(KEY_SPACE)],
		[29, func(): _send_key(KEY_W, true); _send_key(KEY_K, true)],
		[31, func(): _check_sprint(true, "remapped K starts sprint")],
		[33, func(): _send_key(KEY_ESCAPE, true); _send_key(KEY_ESCAPE, false)],
		[34, func():
			check(launch.menu_open(), "Esc opens the menu with K held")
			_send_key(KEY_K, false)
			check(not Input.is_key_pressed(KEY_SHIFT), "releasing K in the menu releases the remapped Shift")
			_send_key(KEY_K, true)
			check(not Input.is_key_pressed(KEY_SHIFT), "pressing K in the menu does not press Shift")],
		[35, func(): _send_key(KEY_ESCAPE, true); _send_key(KEY_ESCAPE, false)],
		[38, func():
			check(not launch.menu_open(), "Esc resumes")
			_check_sprint(false, "no sprint after resume: the menu press did not leak")
			_send_key(KEY_K, false)
			_send_key(KEY_K, true)],
		[41, func(): _check_sprint(true, "a new K press in the match sprints again")],
		[42, func():
			_send_key(KEY_K, false)
			_l3(true)],   # L3 sprints on the pad (LT is Grab since #517)
		[45, func():
			_check_sprint(true, "L3 sprints")
			_send_key(KEY_ESCAPE, true); _send_key(KEY_ESCAPE, false)],
		[46, func():
			check(launch.menu_open(), "Esc opens the menu with L3 held")
			_l3(false)
			check(not Input.is_key_pressed(KEY_SHIFT), "releasing L3 in the menu releases sprint")
			_l3(true)
			check(not Input.is_key_pressed(KEY_SHIFT), "pressing L3 in the menu does not sprint")
			_l3(false)
			_send_key(KEY_ESCAPE, true); _send_key(KEY_ESCAPE, false)],
		[49, func(): _check_sprint(false, "no sprint after resume from the L3 release")],
		[50, _finish],
	]

func _check_sprint(expected: bool, message: String) -> void:
	var athlete = main.world.get_athlete(main.controlled_id)
	check(athlete.last_sprinting == expected, "%s (sprinting=%s, shift=%s)" % [message, athlete.last_sprinting, Input.is_key_pressed(KEY_SHIFT)])

func _finish() -> void:
	_send_key(KEY_W, false)
	if launch.menu_open():
		launch._close_overlay()
	launch._xlate = saved_xlate
	main.get_tree().current_scene = previous_scene

func _send_key(code: int, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _l3(down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_LEFT_STICK
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()
