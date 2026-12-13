extends "res://tests/visual/harness.gd"
## #870: check the longest 7v7 roster through the real host lobby HUD and ready key.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	var port := 30000 + port_rng.randi() % 19000
	check(game._host_game(port, {"size": 7, "advertise": "127.0.0.1"}) != "", "private 7v7 lobby opens")
	if not game.is_server():
		await finish()
		return
	game.lobby.code = "ABCDE-FGHJK"
	game.lobby.set_name(1, "Coach")
	var names: Array[String] = []
	for index in range(1, 14):
		var name := "Wide Receiver %02d" % index
		var id := 100 + index
		names.append(name)
		game.lobby.add(id, name)
		game.lobby.set_ready(id, true)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(20.0, 12.0, -10.0)
	camera.look_at(Vector3(20.0, 1.0, -34.0))
	camera.make_current()
	await _frames(8)
	var hud: Label = game.hud
	var viewport := root.get_visible_rect().size
	var entries := hud.text.split(", ")
	check(hud.text.contains("14/14 players") and names.all(func(name): return _has_ready_mark(entries, name)),
		"all 13 remote names and their ready marks are present")
	check(hud.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART, "lobby text can wrap at the viewport edge")
	check(hud.get_rect().end.x <= viewport.x and hud.get_rect().end.y <= viewport.y
		and hud.get_visible_line_count() == hud.get_line_count(), "every line fits inside the viewport")
	check(hud.text.contains("Invite code: ABCDE-FGHJK") and hud.text.contains("quarter length"),
		"the invite code and host controls remain in the lobby text")
	await capture("full-7v7-lobby-roster")

	var ready := InputEventKey.new()
	ready.keycode = KEY_ENTER
	ready.pressed = true
	game._unhandled_key_input(ready)
	await _frames(2)
	check(game.lobby.players[1]["ready"] and _has_ready_mark(hud.text.split(", "), "Coach"),
		"Enter shows the host's ready mark")
	game._step_lobby()
	await _frames(8)
	check(not game.in_lobby() and hud.autowrap_mode == TextServer.AUTOWRAP_OFF,
		"the first match HUD uses its usual layout")
	await finish()

func _has_ready_mark(entries: PackedStringArray, name: String) -> bool:
	return Array(entries).any(func(entry): return entry.contains(name) and entry.contains("\u00a0✓"))

func _frames(count: int) -> void:
	for _i in count:
		await process_frame
