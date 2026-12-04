extends "res://tests/flow/segment.gd"
## #662: a pad QB hot-routes through the real Launch pad layer. The pad has no pitch button, so
## before the snap its Y (spin right) picks the receiver like H, and the pill names Y and B.
## In live play Y is spin again: it must not pitch the ball to the back.

const Controls := preload("res://src/ui/controls.gd")

var previous_scene: Node
var left_id := -1

func setup() -> void:
	main.opening_kickoff = false
	main.configure(5)
	main.auto_next = false
	main.pov_enabled = false
	main.series.start(0, 30.0)
	main.set_controlled(main.my_id)
	previous_scene = main.get_tree().current_scene
	main.get_tree().current_scene = main   # Launch translates gamepad input in the match scene

func steps() -> Array:
	return [
		[4, func():
			main.do_action({"a": "play", "p": "Mesh"})
			left_id = main.world.receivers_in_order()[0].id
			_tap(JOY_BUTTON_Y)],
		[6, func():
			check(main.hot_route.target_id == left_id, "pad Y points at the left WR (as H does)")
			main.hot_route.on_render()
			check(main.hot_route.label.text == "L WR: IN   ·   B route  ·  Y next", "the pill names the pad buttons: %s" % main.hot_route.label.text)
			_tap(JOY_BUTTON_B)],
		[8, func():
			var w = main.world
			check(w.hot_route_id == left_id and w.route_of[left_id] == "CURL", "pad B hot-routes the left WR from IN to CURL")
			_tap(JOY_BUTTON_A)],
		[40, func():
			var w = main.world
			check(w.phase == w.Phase.LIVE and w.ball.is_held_by(main.my_id), "pad A snapped; the QB has the ball")
			var rb = w.find_role(0, main.Athlete.Role.RB)
			rb.position = w.get_athlete(main.my_id).position + Vector2(2.0, 0.0)   # beside the QB: H would pitch to him
			check(w.pitch_receiver(main.my_id) == rb, "the back is in pitch range")
			_tap(JOY_BUTTON_Y)],
		[43, func():
			check(main.world.ball.is_held_by(main.my_id), "live play: pad Y spins, it doesn't pitch")
			flow._force_dead_if_live()
			main.hot_route.target_id = -1   # the pick is client state that outlives the play; qb_hot_route starts clean
			main.get_tree().root.get_node("Launch").pad_last = false
			main.get_tree().current_scene = previous_scene],
	]

## A pad button press and release through Launch, which presses the button's default key.
func _tap(button: JoyButton) -> void:
	for down in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = button
		event.pressed = down
		Input.parse_input_event(event)
		Input.flush_buffered_events()
