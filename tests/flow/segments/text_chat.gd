extends "res://tests/flow/segment.gd"
## #863: text chat through the real input path (Input.parse_input_event: Launch, the chat box, the
## component's and main.gd's key handlers). Y opens the box without typing a "y"; held W while
## typing writes "w" and doesn't move the live athlete (the same hold moves him once the box is
## closed); a key rebound to an action (P as Snap) types its letter; Tab switches to all without the
## scoreboard; Enter sends; Esc closes without the pause menu. A held Throw doesn't reach while
## typing, and does once the box is closed (#822: the client sends and predicts this same read).

const Controls := preload("res://src/ui/controls.gd")
const MatchInput := preload("res://src/game/match_input.gd")

class HeldThrow extends Node:
	func throw_held() -> bool:
		return true

var previous_scene: Node
var start := Vector2.ZERO
var typed_moved := 0.0

func setup() -> void:
	main.configure(7)
	main.pov_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 40.0)
	main.set_controlled(main.my_id)
	main.play_picker_open = false
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main   # Launch handles keys as in a real match
	main.get_node("/root/Launch")._xlate = Controls.translation({"snap": KEY_P})   # in memory only

func steps() -> Array:
	return [
		[3, func(): flow._key(KEY_SPACE)],
		[6, func():
			_press(KEY_Y, "y")
			_release(KEY_Y)
			check(main.text_chat.typing() and main.text_chat.box.text == "", "Y opens the chat box and types nothing")
			start = _me().position
			_press(KEY_W, "w")],
		[26, func():
			typed_moved = _me().position.distance_to(start)
			check(Input.is_key_pressed(KEY_W) and main.text_chat.box.text == "w", "the held W typed a w")
			check(typed_moved < 0.05, "typing doesn't move the athlete (%.2f yd)" % typed_moved)
			check(not _reach(), "a held Throw doesn't reach while typing (#822)")
			_press(KEY_P, "p")
			_release(KEY_P)
			check(main.text_chat.box.text == "wp" and main.world.phase == main.World.Phase.LIVE, "P (bound to Snap) types a p")
			_press(KEY_TAB, "")
			check(main.text_chat.to_all and not main.scoreboard_held, "Tab switches to all chat, no scoreboard")
			_release(KEY_TAB)
			_press(KEY_ENTER, "")
			var sent: String = main.text_chat.lines[-1][0] if not main.text_chat.lines.is_empty() else ""
			check(not main.text_chat.typing() and sent.begins_with("ALL · ") and sent.ends_with(": wp"), "Enter sends the line to all: " + sent)
			start = _me().position],
		[46, func():
			check(_me().position.distance_to(start) > 0.5, "the same held W moves him once the box is closed")
			check(_reach(), "the same held Throw reaches once the box is closed (#822)")
			_release(KEY_W)
			_press(KEY_Y, "y")
			_press(KEY_ESCAPE, "")
			var launch = main.get_node("/root/Launch")
			check(not main.text_chat.typing() and not launch.menu_open(), "Esc closes the box, not into the pause menu")],
		[48, _finish],
	]

func _reach() -> bool:
	var held := HeldThrow.new()
	var reach: bool = MatchInput.read(Vector2.ZERO, false, null, true, held)["reach"]
	held.free()
	return reach

func _me():
	return main.world.get_athlete(main.my_id)

func _press(code: int, text: String) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.unicode = text.unicode_at(0) if text != "" else 0
	ev.pressed = true
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _release(code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

func _finish() -> void:
	for code in [KEY_Y, KEY_ESCAPE, KEY_ENTER]:
		_release(code)
	main.get_tree().current_scene = previous_scene
	var launch = main.get_node("/root/Launch")
	launch._xlate = Controls.translation(launch.settings.bindings)
