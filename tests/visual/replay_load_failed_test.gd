extends "res://tests/visual/harness.gd"
## #501: a menu launch of a replay that won't load (the post-game "Watch replay" button skips the
## Replays screen's pre-check) goes back to the menu with the reason in the status tab, instead of
## starting a normal match. Covers a newer build's file and a file that's gone. Both keep the game
## overview: the menu reopens on it and the footer still offers Last game (#594). (The CLI's
## non-zero exit: tests/test_replay_launch.gd.)

const Replay := preload("res://src/sim/replay.gd")
const DIR := "user://failed_replays"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings_path = "user://test_replay_load_failed_settings.cfg"
	launch.settings.player_name = "Ace"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var newer := DIR.path_join("newer.replay")
	var f := FileAccess.open_compressed(newer, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": Replay.VERSION + 1, "meta": {"size": 7}, "plays": [],
		"frames": [PackedFloat32Array([1, 0, 0, 0])]})
	f.close()
	# The game scene opens and leaves within a few frames, so watch it from the tree.
	var seen := {}
	node_added.connect(func(n):
		if n.scene_file_path == launch.GAME_SCENE and n.get_parent() == root:
			n.tree_exiting.connect(func(): seen["viewer"] = n.replay_viewer))

	# Back from a match whose saved replay this build can't read: press Watch replay.
	launch.go_to_menu("", {"score": [21, 14], "winner": 0, "my_team": 0, "team_names": ["HELIOS", "NEBULA"],
		"mode": "classic", "size": 5, "my_lines": ["QB: 12/18 160yd 2TD 0INT"], "replay": newer,
		"teams": [{"pass_yds": 160, "rush_yds": 40, "td": 3}, {"pass_yds": 90, "rush_yds": 70, "td": 2}],
		"potg": [{"team": 0, "pos": "QB", "name": "Ace", "number": 12, "title": "PLAYER OF THE GAME", "lines": ["12/18 160 YDS 2 TD"]}]})
	var menu = await _menu()
	if menu == null:
		finish()
		return
	var watch: Button = null
	for b in menu.content.find_children("*", "Button", true, false):
		if b.text.to_lower() == "watch replay":
			watch = b
	check(menu.current == "overview" and watch != null, "the game overview offers Watch replay")
	if watch == null:
		finish()
		return
	watch.pressed.emit()
	await _game_left(seen)
	check(seen.has("viewer") and not seen["viewer"], "the game scene opened without a viewer and left")
	menu = await _menu()
	if menu == null:
		finish()
		return
	_check_status(menu, Replay.version_problem(Replay.VERSION + 1))
	_check_overview_kept(menu)
	_settle(menu)
	await _frames(3)
	await capture("replay-load-failed-menu-status")

	# A menu launch whose file is gone (deleted after the overview listed it).
	seen.clear()
	launch.start_game({"replay": DIR.path_join("gone.replay")})
	await _game_left(seen)
	check(seen.has("viewer") and not seen["viewer"], "the game scene opened without a viewer and left")
	menu = await _menu()
	if menu != null:
		_check_status(menu, "Couldn't open the replay gone.replay.")
		_check_overview_kept(menu)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(newer))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR))
	finish()

func _game_left(seen: Dictionary) -> void:
	for frame in 120:
		if seen.has("viewer"):
			return
		await process_frame

func _menu():
	for frame in 120:
		if current_scene != null and current_scene.scene_file_path == root.get_node("Launch").MENU_SCENE:
			break
		await process_frame
	var menu = current_scene
	check(menu != null and menu.scene_file_path == root.get_node("Launch").MENU_SCENE, "on the menu")
	if menu == null or menu.scene_file_path != root.get_node("Launch").MENU_SCENE:
		return null
	await _frames(10)
	return menu

func _check_status(menu, want: String) -> void:
	check(menu.status_label.text == want and menu.status_label.is_visible_in_tree(),
		"status tab says why: '%s' (got '%s')" % [want, menu.status_label.text])

func _check_overview_kept(menu) -> void:
	check(menu.current == "overview" and not root.get_node("Launch").last_match.is_empty(), "back on the game overview")
	var last_game: Array = menu.find_children("*", "Button", true, false).filter(func(b): return b.text == "LAST GAME")
	check(last_game.size() == 1, "footer still offers Last game")

## Same freeze as team_stats_scrollbar_test.gd: lobby camera, idle animations and the music clock (#124).
func _settle(menu) -> void:
	var lobby = menu.lobby
	lobby.set_process(false)
	lobby._t = 0.0
	lobby._shift = lobby._shift_to
	lobby._process(0.0)
	for animation in lobby.find_children("*", "AnimationPlayer", true, false):
		if animation.is_playing():
			animation.seek(0.0, true)
			animation.pause()
	menu.music.set_process(false)
	menu.music.player.stop()
	menu.music._process(0.0)

func _frames(n: int) -> void:
	for i in n:
		await process_frame
