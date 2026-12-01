extends "res://tests/visual/harness.gd"
## #264: the Difficulty row (Easy / Normal / Hard) on the "Vs bots" screen, with Hard picked,
## and the same row under "Private match" on the Online screen, where a host sets the bots' level.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	launch.settings.player_name = "Ace"
	launch.settings.upnp = false              # never touch a real router from tests
	var menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	root.add_child(menu)
	current_scene = menu
	await _frames(3)
	menu.show_screen("bots")
	await _frames(2)
	var picker = menu.content.find_child("DifficultyPicker", true, false)
	check(picker != null and picker.buttons["normal"].button_pressed, "vs bots: Difficulty row starts on Normal")
	picker.buttons["hard"].pressed.emit()
	picker.buttons["hard"].button_pressed = true
	await _frames(2)
	check(launch.settings.bot_difficulty == "hard" and picker.buttons["hard"].button_pressed
		and not picker.buttons["normal"].button_pressed, "Hard picked and saved")
	await capture("bots-difficulty-hard")
	menu.show_screen("online")
	await _frames(2)
	var host_picker = menu.content.find_child("DifficultyPicker", true, false)
	check(host_picker != null and host_picker.buttons["hard"].button_pressed, "host screen shows the saved Hard pick")
	await capture("host-difficulty-hard")
	finish()

func _frames(n: int) -> void:
	for i in n:
		await process_frame
