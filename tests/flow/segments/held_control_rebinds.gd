extends "res://tests/flow/segment.gd"
## #824: real keyboard and pad events respect remaps and release their own source.

const Controls := preload("res://src/ui/controls.gd")
const MatchInput := preload("res://src/game/match_input.gd")
const DEFAULT_KEYS := [KEY_D, KEY_SHIFT, KEY_C, KEY_CTRL]
const REBOUND_KEYS := [KEY_U, KEY_P, KEY_B, KEY_Y]

var launch: Node
var prior_scene: Node
var prior_translation: Dictionary
var prior_pad_last: bool

func setup() -> void:
	main.configure(3)
	main.pov_enabled = false
	prior_scene = flow.current_scene
	flow.current_scene = main
	launch = flow.root.get_node("Launch")
	prior_translation = launch._xlate
	prior_pad_last = launch.pad_last
	launch._xlate = Controls.translation({"move_right": KEY_U, "sprint": KEY_P, "low": KEY_B, "lob": KEY_Y})

func steps() -> Array:
	return [
		[1, func():
			_keys(DEFAULT_KEYS, true)
			_check_held(false, "old defaults are disabled")
			_keys(DEFAULT_KEYS, false)
			_keys(REBOUND_KEYS, true)
			_check_held(true, "each rebound key activates its action")],
		[3, func():
			_pad_sprint(true)
			_keys(REBOUND_KEYS, false)
			_check_held(false, "rebound movement, Low and Lob release independently", true)
			flow._hold(KEY_P, true)
			_pad_sprint(false)
			check(_input().sprint, "letting go of L3 leaves the rebound Sprint key held")
			flow._hold(KEY_ESCAPE, true)
			flow._hold(KEY_ESCAPE, false)],
		[5, func():
			check(launch.menu_open(), "the pause menu opened with Sprint held")
			flow._hold(KEY_P, false)
			flow._hold(KEY_ESCAPE, true)
			flow._hold(KEY_ESCAPE, false)],
		[7, func():
			check(not launch.menu_open(), "the match resumed")
			_check_held(false, "releasing Sprint in the pause menu clears it")
			launch._xlate = {}
			flow._hold(KEY_SHIFT, true)
			_pad_sprint(true)
			_pad_sprint(false)
			check(_input().sprint, "letting go of L3 leaves the default Shift key held")
			flow._hold(KEY_SHIFT, false)
			check(not _input().sprint, "releasing both sources clears the default Sprint hold")
			flow._hold(KEY_SHIFT, true)
			launch.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
			check(not _input().sprint, "losing focus clears held controls")
			flow._hold(KEY_SHIFT, false)
			launch._xlate = prior_translation
			launch.pad_last = prior_pad_last
			flow.current_scene = prior_scene],
	]

func _check_held(expected: bool, message: String, pad_sprint := false) -> void:
	var inputs := _input()
	check((inputs.dir != Vector2.ZERO) == expected, "%s: Move Right" % message)
	check(inputs.sprint == (expected or pad_sprint), "%s: Sprint" % message)
	check(inputs.low == expected, "%s: Low" % message)
	check(main.lob_held() == expected, "%s: Lob" % message)

func _input() -> Dictionary:
	return MatchInput.read(main.read_input(), false, null, false, launch)

func _keys(codes: Array, held: bool) -> void:
	for code in codes:
		flow._hold(code, held)

func _pad_sprint(held: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_LEFT_STICK
	event.pressed = held
	Input.parse_input_event(event)
	Input.flush_buffered_events()
