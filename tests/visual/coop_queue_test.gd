extends "res://tests/visual/harness.gd"
## #263: the Play online screen's Matchmaking row offers a "Co-op vs bots" queue next to Quick
## match and Ranked, fully on screen inside the side panel.

const MENU_SCENE := "res://scenes/menu.tscn"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings_path = "user://test_coop_queue_settings.cfg"   # never leak into later cases
	launch.settings.player_name = "Rookie"   # home screen, not first-run
	launch.go_to_menu()
	var menu = null
	for frame in 80:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == MENU_SCENE:
			menu = current_scene
			break
	check(menu != null, "menu loaded")
	if menu == null:
		finish()
		return
	menu.show_screen("online")
	for frame in 10:
		await process_frame
	var coop: Button = null
	var quick: Button = null
	for b in menu.content.find_children("*", "Button", true, false):
		if b.text.to_upper() == "CO-OP VS BOTS":
			coop = b
		elif b.text.to_upper() == "QUICK MATCH":
			quick = b
	check(coop != null and coop.is_visible_in_tree(), "Co-op vs bots button shown on Play online")
	if coop != null and quick != null:
		check(coop.get_parent() == quick.get_parent(), "it sits in the Matchmaking row with Quick match and Ranked")
		var r: Rect2 = coop.get_global_rect()
		check(menu.panel.get_global_rect().encloses(r) and root.get_visible_rect().encloses(r),
			"the button is fully inside the panel and window (%s)" % str(r))
		var font := coop.get_theme_font("font")
		var w := font.get_string_size(coop.text.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, coop.get_theme_font_size("font_size")).x
		check(w <= r.size.x, "its label is not clipped (%.0f text in %.0f px)" % [w, r.size.x])
	await capture("coop-queue-entry")
	finish()
