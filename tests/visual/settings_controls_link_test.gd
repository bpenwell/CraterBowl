extends "res://tests/visual/harness.gd"
## #286: the menu footer's CONTROLS link opens Settings scrolled to the Controls section (heading
## and the first rebind rows in view), not to the Player / Video sections at its top.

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
	var link: Button = null
	for b in menu.get_node("Footer").find_children("*", "Button", true, false):
		if b.text == "CONTROLS":
			link = b
	check(link != null, "footer has a CONTROLS link")
	if link == null:
		finish()
		return
	link.pressed.emit()
	await _frames(10)   # the scroll waits a frame for layout; the rest lets the panel settle
	check(menu.current == "settings", "the link opens Settings")
	var heading: Label = null
	for c in menu.content.get_children():
		if c is Label and c.text == "CONTROLS":
			heading = c
	var view: Rect2 = menu.content_scroll.get_global_rect()
	check(heading != null and view.encloses(heading.get_global_rect()), "Controls heading is inside the panel's view")
	check(menu.content_scroll.scroll_vertical > 0, "Settings is scrolled down (%d px)" % menu.content_scroll.scroll_vertical)
	var bind: Control = menu.content.find_child("Bind_move_up", true, false)
	check(bind != null and view.encloses(bind.get_global_rect()), "the first rebind row is in view too")
	await capture("settings-controls-link")
	finish()

func _frames(n: int) -> void:
	for i in n:
		await process_frame
