extends SceneTree
## #494: a matchmaker that rejects the enqueue (`{k: queued, ok: false}`: unknown mode or
## size, or an older matchmaker that lacks a newer queue mode) sends the player back to the
## menu with a reason instead of SEARCHING... forever. Real path: Launch.start_game with the
## menu's queue options -> main scene -> MMClient, against an in-process matchmaker.
##   1. control: a valid casual queue is accepted and stays searching.
##   2. a queue mode the matchmaker doesn't know: back on the menu reading the reason, from
##      the warm-up on the training ground as a menu queue does.
## Run: godot --headless --path . --fixed-fps 60 -s res://tests/queue_rejected_flow.gd
## (tests/test_queue_rejected.gd runs it as a child, so it gates check.sh via test.sh).

const MMServer := preload("res://src/net/mm_server.gd")
const MENU_SCENE := "res://scenes/menu.tscn"
const GAME_SCENE := "res://scenes/main.tscn"
const WANT := "The matchmaker couldn't queue you"
const FILES := ["user://test_queue_rejected_settings.cfg", "user://test_queue_rejected_profile.json",
	"user://test_queue_rejected_ranked.json", "user://test_queue_rejected_lb.json"]

var ok := true

func check(cond: bool, msg: String) -> void:
	print(("QUEUE FLOW OK   " if cond else "QUEUE FLOW FAIL ") + msg)
	if not cond:
		ok = false

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings_path = FILES[0]
	var mm = MMServer.new()
	mm.name = "TestMM"
	root.add_child(mm)
	var port := 0
	for attempt in 20:
		var p := 31000 + randi() % 4000
		if mm.start(p) == OK:
			port = p
			break
	check(port != 0, "matchmaker listening on %d" % port)
	var opts := {"mm": "127.0.0.1:%d" % port, "size": 3, "profile-file": FILES[1],
		"ranked-file": FILES[2], "leaderboard-file": FILES[3]}

	# 1. Control: an accepted enqueue keeps searching.
	launch.start_game(opts.merged({"queue": "casual", "no-warmup": true}))
	var game = await _wait_scene(GAME_SCENE)
	for frame in 300:
		await process_frame
		if mm.mm.queue.size() == 1:
			break
	for frame in 30:
		await process_frame
	check(mm.mm.queue.size() == 1, "valid casual queue accepted by the matchmaker")
	check(current_scene == game and game.searching(), "accepted queue stays searching")

	# 2. Rejected: a queue mode this matchmaker doesn't know (with the menu's training-ground warm-up).
	launch.start_game(opts.merged({"queue": "nosuchmode"}))
	game = await _wait_scene(GAME_SCENE)
	check(game != null and game.searching(), "rejected queue starts out searching")
	var menu = await _wait_scene(MENU_SCENE, 300)
	check(menu != null, "rejected queue returns to the menu")
	if menu != null:
		check(menu.status_label.text == WANT and menu.status_label.is_visible_in_tree(),
			"menu status reads '%s' (got '%s')" % [WANT, menu.status_label.text])
	for f in FILES:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(f))
	print("QUEUE REJECTED FLOW %s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)

func _wait_scene(path: String, frames: int = 120):
	for frame in frames:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == path:
			return current_scene
	return null
