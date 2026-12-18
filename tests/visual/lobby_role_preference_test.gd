extends "res://tests/visual/harness.gd"
## #855: the host's position preference appears next to their lobby name.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var port := port_rng.randi_range(28000, 29999)
	var code: String = game._host_game(port, {"size": 5, "advertise": "127.0.0.1"})
	check(not code.is_empty(), "the private lobby opened")
	if code.is_empty():
		await finish()
		return
	game.lobby.code = "ABCDE-FGHJK"
	game.lobby.set_name(1, "Coach")
	game.lobby.add(100, "Guest")
	await _frames(12)
	check(game.hud.text.contains("Coach (Any)") and game.hud.text.contains("Guest (Any)"),
		"the lobby shows both players' default preferences")
	check(game.hud.text.contains("preferred position"), "the lobby names the preference control")
	await capture("lobby-position-any")

	var event := InputEventKey.new()
	event.keycode = KEY_V
	event.pressed = true
	game._unhandled_key_input(event)
	await _frames(12)
	check(game.hud.text.contains("Coach (QB)") and game.hud.text.contains("Guest (Any)"),
		"only the player using the control changes role")
	await capture("lobby-position-qb")
	await finish()

func _frames(count: int) -> void:
	for i in count:
		await process_frame
