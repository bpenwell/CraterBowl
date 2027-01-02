extends "res://tests/visual/harness.gd"
## #1007: the main menu works from a gamepad, and its hints say so. Real pad button events go in
## through the viewport. A and B are Godot's ui_accept / ui_cancel (Launch adds them): A presses the
## focused button (opens the mode list; presses PLAY), B closes the list and goes back to home from
## another screen. RB and LB step the home mode. After a pad press the home hints read A / LB/RB / B;
## a key press switches them back to ENTER / TAB / ESC. Keyboard fixes found on the way: Tab steps
## the mode even though PLAY has focus (GUI focus stepping took it), and Enter on a focused button
## presses only that button (it also launched PLAY).

const PadHint := preload("res://src/ui/pad_hint_label.gd")

## Stands in for Launch.start_game so pressing PLAY records the launch instead of starting a match.
class Rec:
	var opts := {}
	var launches := 0
	var real
	var settings:
		get: return real.settings
	func start_game(o: Dictionary) -> void:
		opts = o
		launches += 1
	func save_settings() -> void: real.save_settings()
	func version() -> String: return real.version()

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings_path = "user://test_menu_pad_settings.cfg"
	launch.settings.player_name = "Ace"
	launch.settings.upnp = false
	var menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	menu.profile_path = "user://test_menu_pad_profile.json"
	menu.ranked_path = "user://test_menu_pad_ranked.json"
	root.add_child(menu)
	current_scene = menu
	await _frames(10)
	var rec := Rec.new()
	rec.real = launch
	menu.launch = rec
	check(menu.current == "home" and not launch.pad_last, "home screen, no pad press yet")
	check(InputMap.action_has_event("ui_accept", _button(JOY_BUTTON_A)) and InputMap.action_has_event("ui_cancel", _button(JOY_BUTTON_B)),
		"a pad's A / B are ui_accept / ui_cancel")
	check(_hints(menu) == ["ENTER  PLAY  ·  TAB  CHANGE MODE", "ENTER", "TAB", "ESC"], "keyboard hints %s" % [_hints(menu)])

	var modes: Array = menu.MODES.map(func(m): return m["id"])
	var first: String = menu.mode_id
	var second: String = modes[(modes.find(first) + 1) % modes.size()]
	await _pad(JOY_BUTTON_RIGHT_SHOULDER)
	check(menu.mode_id == second, "RB picks the next home mode (%s -> %s)" % [first, menu.mode_id])
	check(launch.pad_last and _hints(menu) == ["A  PLAY  ·  LB/RB  CHANGE MODE", "A", "LB/RB", "B"],
		"after a pad press the hints name pad buttons %s" % [_hints(menu)])
	await _pad(JOY_BUTTON_LEFT_SHOULDER)
	check(menu.mode_id == first, "LB steps back to %s (%s)" % [first, menu.mode_id])
	await capture("menu-pad-hints")

	menu.mode_button.grab_focus()
	await _pad(JOY_BUTTON_A)
	check(menu.mode_popup.visible and rec.launches == 0, "A on CHANGE opens the mode list, launches nothing (%d)" % rec.launches)
	await _pad(JOY_BUTTON_B)
	check(not menu.mode_popup.visible and menu.current == "home", "B closes the mode list")
	menu.play_button.grab_focus()
	await _pad(JOY_BUTTON_A)
	check(rec.launches == 1 and rec.opts.get("size") == "5" and rec.opts.get("mode") == "classic",
		"A on PLAY launches the home mode once (%d: %s)" % [rec.launches, rec.opts])

	menu.show_screen("online")
	await _frames(2)
	await _pad(JOY_BUTTON_B)
	check(menu.current == "home", "B on Online goes back to home (%s)" % menu.current)

	menu.play_button.grab_focus()
	await _key(KEY_TAB)
	check(menu.mode_id == second and menu.play_button.has_focus(), "keyboard Tab steps the mode with PLAY focused (%s)" % menu.mode_id)
	check(not launch.pad_last and _hints(menu)[0] == "ENTER  PLAY  ·  TAB  CHANGE MODE", "a key press switches the hints back %s" % [_hints(menu)])
	menu.mode_button.grab_focus()
	await _key(KEY_ENTER)
	check(menu.mode_popup.visible and rec.launches == 1, "keyboard Enter on CHANGE opens the list, launches nothing (%d)" % rec.launches)
	menu.mode_popup.hide()
	menu.launch = launch
	finish()

## The home hint under the mode button, then the key column's caps (Play, Mode, Back).
func _hints(menu) -> Array:
	return menu.find_children("*", "Label", true, false).filter(func(l): return l.get_script() == PadHint).map(func(l): return l.text)

## A pad button press and release, as a pad sends them.
func _pad(button: int) -> void:
	for down in [true, false]:
		var e := _button(button)
		e.pressed = down
		root.push_input(e)
		await _frames(3)

func _button(button: int) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	return e

## A real key press and release.
func _key(code: int) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.pressed = down
		root.push_input(e)
		await _frames(3)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
