extends "res://tests/visual/harness.gd"
## #649: Settings -> Controls refuses a fixed match key. Snap is clicked, M (the host's lobby mode,
## read literally by the match) is pressed: Snap keeps Space and the status tab says why. K was the
## example until #207 made the kick call a rebindable action.

const UITheme := preload("res://src/ui/ui_theme.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings_path = "user://test_rebind_reserved_key_settings.cfg"   # never leak into later cases
	launch.settings.player_name = "Ace"   # home screen, not first-run
	launch.settings.upnp = false          # never touch a real router from tests
	launch.settings.bindings = {}
	var menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	root.add_child(menu)
	current_scene = menu
	await _frames(3)
	menu.show_screen("settings")
	await _frames(2)
	var bind: Button = menu.content.find_child("Bind_snap", true, false)
	check(bind != null, "Settings lists the Snap binding")
	if bind == null:
		finish()
		return
	bind.pressed.emit()
	var k := InputEventKey.new()
	k.keycode = KEY_M
	k.physical_keycode = KEY_M
	k.pressed = true
	root.push_input(k)   # the real capture path: _unhandled_key_input -> capture_binding
	UITheme.scroll_to_heading(menu.content_scroll, "Controls")   # Settings opened at its top
	await _frames(10)   # the scroll waits a frame for layout; the rest lets the panel settle
	check(not launch.settings.bindings.has("snap"), "Snap is not bound to M")
	bind = menu.content.find_child("Bind_snap", true, false)
	check(bind != null and bind.text == "Space", "the Snap button still shows Space: %s" % (bind.text if bind else "missing"))
	check(menu.status_bar.visible and menu.status_label.text == "M is fixed in matches (lobby mode). Pick another key.",
		"the status tab says why: %s" % menu.status_label.text)
	var view: Rect2 = menu.content_scroll.get_global_rect()
	check(bind != null and view.encloses(bind.get_global_rect()), "the Snap row is in view")
	await capture("settings-rebind-reserved-key")
	DirAccess.remove_absolute(launch.settings_path)
	finish()

func _frames(n: int) -> void:
	for i in n:
		await process_frame
