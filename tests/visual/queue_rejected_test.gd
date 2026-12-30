extends "res://tests/visual/harness.gd"
## #494: the matchmaker rejects the enqueue (`queued ok=false`: here a queue mode it doesn't
## know, as an older matchmaker would for a newer mode). The menu's queue path (Launch.start_game
## -> main scene -> training-ground warm-up) goes back to the menu reading
## "The matchmaker couldn't queue you" instead of searching forever.

const MMServer := preload("res://src/net/mm_server.gd")
const MENU_SCENE := "res://scenes/menu.tscn"
const WANT := "The matchmaker couldn't queue you"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings_path = "user://test_queue_rejected_settings.cfg"
	launch.settings.player_name = "Rookie"
	var mm = MMServer.new()
	mm.name = "TestMM"
	root.add_child(mm)
	var port := PortPick.free_port(32000, 33999)
	check(mm.start(port) == OK, "matchmaker listening on %d" % port)
	launch.start_game({"queue": "nosuchmode", "mm": "127.0.0.1:%d" % port, "size": 5})
	var searched := false
	for frame in 400:
		await process_frame
		if current_scene != null and current_scene.scene_file_path != MENU_SCENE and current_scene.has_method("searching"):
			searched = searched or current_scene.searching()
		elif searched and current_scene != null and current_scene.scene_file_path == MENU_SCENE:
			break
	for frame in 10:
		await process_frame
	check(searched, "the queue started searching first")
	var menu = current_scene
	check(menu != null and menu.scene_file_path == MENU_SCENE, "rejected queue returns to the menu")
	if menu != null and menu.scene_file_path == MENU_SCENE:
		check(menu.status_label.text == WANT and menu.status_label.is_visible_in_tree(),
			"menu status reads '%s' (got '%s')" % [WANT, menu.status_label.text])
	check(mm.mm.queue.is_empty(), "the rejected player never queued")
	await capture("queue-rejected-menu-status")
	finish()
