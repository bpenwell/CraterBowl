extends "res://tests/visual/harness.gd"
## #152: the private host's U turns the hurry-up preset on (the lobby shows it), and after an
## ordinary in-bounds tackle the next down lines up with the play-call menu up and PLAY :12 on the
## scorebug. Physics is frozen the tick the down lines up, so the clock reads exactly 12.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_replay = false
	game.toss_cutscene = false
	var port := PortPick.free_port(31000, 44000)
	game._host_game(port, {"advertise": "127.0.0.1"})
	check(game.is_server() and game.in_lobby(), "private lobby opened")
	game.lobby.code = "3Z000-02QE0"   # fixed display text for the capture
	_key(game, KEY_3)   # 3v3: the QB holds the ball, so Space goes straight to a live play
	_key(game, KEY_U)
	for frame in 8:
		await process_frame
	check(game.lobby.settings.get("hurry_up", false) and game.hud.text.contains("Hurry-up on") and game.hud.text.contains("[U] hurry-up"),
		"U turns the preset on in the private lobby and the HUD shows it")
	await capture("hurry-up-host-lobby")

	game.lobby.expected = 1   # let this single rendered player start the test match
	_key(game, KEY_ENTER)
	for frame in 8:
		await process_frame
	check(not game.in_lobby() and game.series.hurry_up and game.match_size == 3, "the 3v3 match starts with the preset on")
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)
	var w = game.world
	_key(game, KEY_SPACE)
	check(w.phase == w.Phase.LIVE, "Space snaps")
	w._whistle("tackle", {"by": -1, "carrier": game.my_id, "team": 0})   # down in bounds behind the line
	for tick in 120:
		if w.phase == w.Phase.PRESNAP:
			break
		await physics_frame
	game.set_physics_process(false)
	for frame in 30:   # overlay text (10-20 Hz) and camera easing settle
		await process_frame
	var overlay = game.pres.overlay
	check(w.phase == w.Phase.PRESNAP and game.series.downs.down == 2 and overlay.down_l.text.begins_with("2ND &"),
		"the next down is up: %s" % overlay.down_l.text)
	check(overlay.play_clock_l.text == "PLAY :12", "the hurry-up play clock: %s" % overlay.play_clock_l.text)
	check(overlay.picker.visible, "the play-call menu is up")
	await capture("hurry-up-play-clock")
	finish()

func _key(game, code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
