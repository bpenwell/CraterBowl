extends "res://tests/visual/harness.gd"
## #646: rebinding a low Settings -> Controls row through a real key press relabels it in place.
## Settings stays scrolled to that row (it used to rebuild and jump back to Player / Video).

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings.player_name = "Ace"   # home screen, not first-run
	launch.settings.upnp = false          # never touch a real router from tests
	var menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	root.add_child(menu)
	current_scene = menu
	await _frames(3)
	menu.show_screen("settings")
	await _frames(3)
	var bind: Button = menu.content.find_child("Bind_try2", true, false)
	check(bind != null, "Settings has a rebind button for the last action")
	if bind == null:
		finish()
		return
	menu.content_scroll.ensure_control_visible(bind)
	await _frames(3)
	var scrolled: int = menu.content_scroll.scroll_vertical
	check(scrolled > 0, "Settings is scrolled down to the last rebind row (%d px)" % scrolled)
	bind.pressed.emit()
	var ev := InputEventKey.new()
	ev.keycode = KEY_B
	ev.physical_keycode = KEY_B
	ev.pressed = true
	root.push_input(ev)
	await _frames(10)
	check(launch.settings.bindings.get("try2") == KEY_B and bind.text == "B", "the row is rebound to B (%s)" % bind.text)
	check(menu.content_scroll.scroll_vertical == scrolled, "Settings keeps its scroll (%d px)" % menu.content_scroll.scroll_vertical)
	check(menu.content_scroll.get_global_rect().encloses(bind.get_global_rect()), "the rebound row is still in the panel's view")
	await capture("settings-rebind-scroll")
	finish()

func _frames(n: int) -> void:
	for i in n:
		await process_frame
