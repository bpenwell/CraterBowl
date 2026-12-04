extends "res://tests/visual/harness.gd"
## #382: picking a replay a newer build saved (stamped above Replay.VERSION) keeps you in the
## Replays menu with the reason in the status tab, instead of launching a viewer that would
## misread the file (or a plain match).
## #502: before any pick, the list shows each file's version, and the newer file's row is greyed and
## tagged "(newer version)" (capture `replay-list-versions`).

const Replay := preload("res://src/sim/replay.gd")
const MENU_SCENE := "res://scenes/menu.tscn"
const DIR := "user://newer_replays"
const NAME := "2099-01-01T12-00-00.replay"
const CURRENT := "2026-11-29T14-02-11.replay"
const UITheme := preload("res://src/ui/ui_theme.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings_path = "user://test_replay_newer_version_settings.cfg"
	launch.settings.player_name = "Rookie"   # home screen, not first-run
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var path := DIR.path_join(NAME)
	var f := FileAccess.open_compressed(path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	f.store_var({"version": Replay.VERSION + 1, "meta": {"size": 7}, "plays": [],
		"frames": [PackedFloat32Array([1, 0, 0, 0])]})
	f.close()
	var cur := Replay.new()
	cur.frames = [PackedFloat32Array([1, 0, 0, 0])]
	cur.save(DIR.path_join(CURRENT))

	launch.go_to_menu("")
	var menu = await _menu()
	if menu == null:
		finish()
		return
	menu.replay_dir = DIR
	menu.show_screen("replays")
	await _settle()
	var row: Button = null
	var current: Button = null
	for b in menu.content.find_children("*", "Button", true, false):
		if b.text.begins_with(NAME.get_basename().to_upper()):
			row = b
		elif b.text.begins_with(CURRENT.get_basename().to_upper()):
			current = b
	check(row != null and current != null, "both files are listed")
	if row == null or current == null:
		finish()
		return
	var want_row := "%s · V%d (NEWER VERSION)" % [NAME.get_basename(), Replay.VERSION + 1]
	check(row.text == want_row, "newer row tagged: '%s'" % row.text)
	check(row.get_theme_color("font_color") == UITheme.REGOLITH, "newer row greyed")
	check(current.text == "%s · V%d" % [CURRENT.get_basename(), Replay.VERSION], "current row: '%s'" % current.text)
	check(not current.has_theme_color_override("font_color"), "current row not greyed")
	await capture("replay-list-versions")
	row.pressed.emit()
	for frame in 30:
		await process_frame
	check(current_scene == menu, "still in the menu: no viewer or match launched")
	if not is_instance_valid(menu) or current_scene != menu:
		await capture("replay-newer-version-refused")   # what launched instead
		finish()
		return
	var want: String = Replay.version_problem(Replay.VERSION + 1)
	check(menu.status_label.text == want and menu.status_label.is_visible_in_tree(),
		"status tab says why: '%s'" % menu.status_label.text)
	check(want.contains("v%d" % (Replay.VERSION + 1)) and want.contains("v%d" % Replay.VERSION), "reason names both versions")
	await capture("replay-newer-version-refused")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR.path_join(CURRENT)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR))
	finish()

func _menu():
	for frame in 80:
		await process_frame
		if current_scene != null and current_scene.scene_file_path == MENU_SCENE:
			break
	var menu = current_scene
	check(menu != null and menu.scene_file_path == MENU_SCENE, "on the menu")
	if menu == null or menu.scene_file_path != MENU_SCENE:
		return null
	await _settle()
	return menu

func _settle() -> void:
	for frame in 10:
		await process_frame
