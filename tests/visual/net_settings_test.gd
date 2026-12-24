extends "res://tests/visual/harness.gd"
## #885 Settings -> Online: "Show connection warnings on teammates' name tags" under the UPnP switch,
## on by default; clicking it off saves `online/net_tag_icons = false`, and a match started after
## that reads it (components/net_quality_hud.gd). `settings-online` is the section after the click.

const Settings := preload("res://src/ui/settings_store.gd")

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
	var upnp: CheckButton = menu.content.find_child("Upnp", true, false)
	var tags: CheckButton = menu.content.find_child("NetTagIcons", true, false)
	check(upnp != null and tags != null and tags.get_index() == upnp.get_index() + 1, "the switch sits under UPnP in Online")
	if tags == null:
		finish()
		return
	check(tags.button_pressed and tags.text == "Show connection warnings on teammates' name tags", "on by default: '%s'" % tags.text)
	tags.button_pressed = false   # what a click does: toggled -> save
	var saved := Settings.new()
	saved.load_file(launch.settings_path)
	check(not launch.settings.net_tag_icons and not saved.net_tag_icons, "off is kept and saved")
	var hud = preload("res://src/game/components/net_quality_hud.gd").new()
	root.add_child(hud)   # _ready reads Launch's settings, as in a match
	check(not hud.tag_icons, "a match started now leaves teammates' tags alone")
	hud.free()
	menu.content_scroll.ensure_control_visible(tags)
	await _frames(3)
	check(menu.content_scroll.get_global_rect().encloses(tags.get_global_rect()), "the switch is on screen")
	await capture("settings-online")
	finish()

func _frames(n: int) -> void:
	for i in n:
		await process_frame
