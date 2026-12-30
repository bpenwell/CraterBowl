extends "res://tests/visual/harness.gd"
## #505: the host's private-lobby setting "Show opponent names". It starts on; the host's
## O key turns it off, and the lobby text shows the state and the key. Clients get it with
## the lobby state (net_client.gd checks the joiner's side). Name tags that read it: #504.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var h = preload("res://scenes/main.tscn").instantiate()
	root.add_child(h)
	current_scene = h
	h.match_size = 5
	h._host_game(PortPick.free_port(28000, 29999), {"size": 5})
	h.lobby.add(100, "Blitz")
	await _refresh()
	check(h.lobby.settings["opponent_names"] and h.hud.text.contains("Opponent names on"), "opponent names start on")
	check(h.hud.text.contains("[O] opponent names"), "host sees the key that toggles it")
	await capture("lobby-opponent-names-on")
	var e := InputEventKey.new()
	e.keycode = KEY_O
	e.pressed = true
	h._unhandled_key_input(e)
	await _refresh()
	check(not h.lobby.settings["opponent_names"] and h.hud.text.contains("Opponent names off"), "host O turns opponent names off")
	await capture("lobby-opponent-names-off")
	finish()

func _refresh() -> void:
	for frame in 10:
		await process_frame
