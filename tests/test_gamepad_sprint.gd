extends "res://tests/test_case.gd"
## #404: Gamepad state is idempotent across repeated trigger and button events.
## #517: LT is Grab now (it used to be a second sprint); L3 still sprints and LB holds Low.
## #892: a chord press lets go of the shoulder's own action (LB + Back quick chat doesn't hold Low).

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

## #309: Launch remembers whether the last press came from the pad, and Controls.hint names the
## pad input then (fair catch / roam: A, kick: RT) or the key again after a key press or click.
## Releases and stick drift don't flip it; an action with no pad input keeps its key name.
func test_pad_press_flips_hints_to_the_pad_button() -> void:
	var launch := MatchLaunch.new()
	assert_true(not launch.pad_last, "keyboard hints until the pad is used")
	var a := InputEventJoypadButton.new()
	a.button_index = JOY_BUTTON_A
	a.pressed = true
	_send(launch, a)
	assert_true(launch.pad_last, "A press: pad hints")
	assert_eq(Controls.hint("snap", {}, launch.pad_last), "A", "fair catch / roam name A")
	assert_eq(Controls.hint("throw", {}, true), "RT", "kick names RT")
	assert_eq(Controls.hint("timeout", {"timeout": KEY_Y}, true), "RB+D-Up", "#207: timeout's pad input is the RB chord")
	assert_eq(Controls.hint("timeout", {"timeout": KEY_Y}, false), "Y", "keyboard: the bound key")
	assert_eq(Controls.fill("PRESS {snap}", {"snap": KEY_B}, true), "PRESS A", "sim text names the pad button")
	a.pressed = false
	_send(launch, a)
	assert_true(launch.pad_last, "a release doesn't flip back")
	var key := InputEventKey.new()
	key.keycode = KEY_SHIFT
	key.pressed = true
	_send(launch, key)
	assert_true(not launch.pad_last, "a key press: keyboard hints again")
	assert_eq(Controls.hint("snap", {}, launch.pad_last), "Space", "back to the key")
	key.pressed = false
	_send(launch, key)
	var drift := InputEventJoypadMotion.new()
	drift.axis = JOY_AXIS_LEFT_X
	drift.axis_value = 0.2
	_send(launch, drift)
	assert_true(not launch.pad_last, "stick drift doesn't count")
	drift.axis = JOY_AXIS_TRIGGER_RIGHT
	drift.axis_value = 0.9
	_send(launch, drift)
	assert_true(launch.pad_last, "RT pulled: pad")
	drift.axis_value = 0.0
	_send(launch, drift)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	_send(launch, click)
	assert_true(not launch.pad_last, "a mouse click: keyboard hints again")
	launch.free()

## #662: the hints that still named keys on a pad. Pitch's jobs outside live play are on Y
## (main.gd reads the pad's spin-right E as H there), the post-game skip names the stick.
func test_pad_hints_name_y_for_pitch_and_the_stick_for_moves() -> void:
	assert_eq(Controls.hint("pitch", {}, true), "Y", "hot-route pick / highlights / quarter length: Y on a pad")
	assert_eq(Controls.hint("pitch", {"pitch": KEY_P}, false), "P", "the keyboard keeps the bound pitch key")
	assert_eq(Controls.PAD_BUTTONS[JOY_BUTTON_Y], "spin_right", "Y presses E, the key main.gd turns into H")
	assert_eq(Controls.hint("move_down", {}, true).to_upper(), "L-STICK DOWN", "post-game: L-STICK DOWN TO SKIP")
	assert_eq(Controls.hint("move_down", {}, false), "S", "keyboard: S TO SKIP")
	for action in Controls.PAD_EXTRA:
		assert_eq(Controls.pad_inputs(action), [Controls.PAD_EXTRA[action]], "%s: an extra only fills an action no button has" % action)
	assert_eq(Controls.fill("{pitch} NEXT", {}, true), "Y NEXT", "sim text gets the pad name too")

## #207: RB held while a d-pad button goes down presses the chord's key instead of the button's
## own; the release lets go of that key even when RB came up first. Plain d-pad is unchanged.
func test_rb_dpad_chords_press_the_missing_actions() -> void:
	var launch := MatchLaunch.new()
	var want := {JOY_BUTTON_DPAD_UP: KEY_T, JOY_BUTTON_DPAD_RIGHT: KEY_K, JOY_BUTTON_DPAD_DOWN: KEY_X, JOY_BUTTON_DPAD_LEFT: KEY_TAB}
	for button in want:
		var plain := Controls.default_key(Controls.PAD_BUTTONS[button])
		_button(launch, JOY_BUTTON_RIGHT_SHOULDER, true)
		assert_true(Input.is_key_pressed(KEY_CTRL), "RB still holds Lob")
		_button(launch, button, true)
		assert_true(Input.is_key_pressed(want[button]), "RB + %s presses %s" % [Controls.PAD_NAMES[button], Controls.key_name(want[button])])
		assert_true(not Input.is_key_pressed(plain), "and not the button's own %s" % Controls.key_name(plain))
		_button(launch, JOY_BUTTON_RIGHT_SHOULDER, false)
		assert_true(Input.is_key_pressed(want[button]), "letting go of RB first keeps the chord held")
		_button(launch, button, false)
		assert_true(not Input.is_key_pressed(want[button]), "the d-pad release lets go of %s" % Controls.key_name(want[button]))
		_button(launch, button, true)
		assert_true(Input.is_key_pressed(plain) and not Input.is_key_pressed(want[button]), "without RB: the button's own key")
		_button(launch, button, false)
		assert_true(not Input.is_key_pressed(plain), "released")
	launch.free()

## #697: LB (Low) + D-Left / D-Right press the QB's spike (L) / kneel (N). LB + D-Down is still a
## dash (a rusher dipping can dash), and with both shoulders held RB's chord wins.
func test_lb_dpad_chords_spike_and_kneel() -> void:
	var launch := MatchLaunch.new()
	for pair in [[JOY_BUTTON_DPAD_LEFT, KEY_L, KEY_1], [JOY_BUTTON_DPAD_RIGHT, KEY_N, KEY_2]]:
		_button(launch, JOY_BUTTON_LEFT_SHOULDER, true)
		assert_true(Input.is_key_pressed(KEY_C), "LB still holds Low")
		_button(launch, pair[0], true)
		assert_true(Input.is_key_pressed(pair[1]) and not Input.is_key_pressed(pair[2]), "LB + %s presses %s, not the try" % [Controls.PAD_NAMES[pair[0]], Controls.key_name(pair[1])])
		_button(launch, JOY_BUTTON_LEFT_SHOULDER, false)
		_button(launch, pair[0], false)
		assert_true(not Input.is_key_pressed(pair[1]), "released")
	_button(launch, JOY_BUTTON_LEFT_SHOULDER, true)
	_button(launch, JOY_BUTTON_DPAD_DOWN, true)
	assert_true(Input.is_key_pressed(KEY_R), "LB + D-Down: dash, no chord")
	assert_true(Input.is_key_pressed(KEY_C), "and Low stays held: a rusher dips and dashes (#892)")
	_button(launch, JOY_BUTTON_DPAD_DOWN, false)
	_button(launch, JOY_BUTTON_RIGHT_SHOULDER, true)
	_button(launch, JOY_BUTTON_DPAD_LEFT, true)
	assert_true(Input.is_key_pressed(KEY_TAB) and not Input.is_key_pressed(KEY_L), "both shoulders: RB's chord (scoreboard)")
	for b in [JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_LEFT_SHOULDER]:
		_button(launch, b, false)
	assert_true(not Input.is_key_pressed(KEY_TAB) and not Input.is_key_pressed(KEY_C), "all released")
	launch.free()

## #892: a chord press lets go of the shoulder's own action, so LB + Back (team quick chat, used
## mid-play) doesn't also hold Low and chop a carrier into contact. RB chords let go of Lob the same way.
func test_chord_press_releases_the_shoulder_action() -> void:
	var launch := MatchLaunch.new()
	for c in [[JOY_BUTTON_LEFT_SHOULDER, KEY_C, JOY_BUTTON_BACK, KEY_U], [JOY_BUTTON_LEFT_SHOULDER, KEY_C, JOY_BUTTON_DPAD_LEFT, KEY_L],
			[JOY_BUTTON_RIGHT_SHOULDER, KEY_CTRL, JOY_BUTTON_DPAD_DOWN, KEY_X]]:
		_button(launch, c[0], true)
		_button(launch, c[2], true)
		assert_true(Input.is_key_pressed(c[3]), "%s presses %s" % [Controls.PAD_NAMES[c[2]], Controls.key_name(c[3])])
		assert_true(not Input.is_key_pressed(c[1]), "and lets go of %s" % Controls.key_name(c[1]))
		_button(launch, c[2], false)
		assert_true(not Input.is_key_pressed(c[3]) and not Input.is_key_pressed(c[1]), "still released with the shoulder held")
		_button(launch, c[0], false)
		_button(launch, c[0], true)
		assert_true(Input.is_key_pressed(c[1]), "pressing the shoulder again holds %s" % Controls.key_name(c[1]))
		_button(launch, c[0], false)
	launch.free()

func _button(launch: MatchLaunch, button: JoyButton, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = down
	_send(launch, e)

func _send(launch: MatchLaunch, event: InputEvent) -> void:
	launch._input(event)
	Input.flush_buffered_events()
