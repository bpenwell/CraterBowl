extends "res://tests/visual/harness.gd"
## #90: the private host's R toggle enables the mercy ending and its FINAL label.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_next = false
	var port := port_rng.randi_range(31000, 44000)
	game._host_game(port, {"advertise": "127.0.0.1"})
	check(game.is_server() and game.in_lobby(), "private lobby opened")
	game.lobby.code = "3Z000-02QE0"   # fixed display text for the capture
	_key(game, KEY_R)
	for frame in 8:
		await process_frame
	check(game.lobby.settings.get("mercy", false) and game.hud.text.contains("Mercy rule on"),
		"R enables the rule in the private lobby and the HUD shows it")
	await capture("mercy-rule-host-lobby")

	game.lobby.expected = 1   # let this single rendered player start the test match
	_key(game, KEY_ENTER)
	for frame in 8:
		await process_frame
	check(not game.in_lobby(), "host started the match")
	game.set_physics_process(false)
	game.series.start(0, 45.0)
	game.series.score = [22, 0]
	game.series.last_result = {"type": "touchdown", "team": 0}
	game.world.phase = game.World.Phase.DEAD
	_key(game, KEY_ENTER)
	check(game.series.state == game.Match.State.TRY and not game.series.is_final(), "the touchdown earns its try")
	game.world.phase = game.World.Phase.DEAD
	game.series.last_result = {"type": "incomplete"}
	_key(game, KEY_ENTER)
	game._render()
	for frame in 8:
		await process_frame
	var overlay = game.pres.overlay
	check(game.series.is_final() and overlay.clock_l.text == "FINAL" and overlay.down_l.text == "MERCY RULE",
		"the final scorebug names the mercy rule after the try")
	check(game.hud.text.contains("FINAL · MERCY RULE"), "the final summary names the mercy rule")
	await capture("mercy-rule-final")
	finish()

func _key(game, code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
