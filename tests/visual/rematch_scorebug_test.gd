extends "res://tests/visual/harness.gd"
## #815: a private match reaches FINAL through the real next-play key. The
## rematch prompt and both scores fit together during the hold before postgame.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_next = false
	game._host_game(port_rng.randi_range(31000, 44000), {"advertise": "127.0.0.1"})
	check(game.is_server() and game.in_lobby(), "private lobby opened")
	game.lobby.expected = 1
	_key(game, KEY_ENTER)
	for frame in 8:
		await process_frame
	check(not game.in_lobby(), "private match started")

	game.set_physics_process(false)
	game.series.start(0, 45.0)
	game.series.clock.quarter = 4
	game.series.clock.remaining = 0.0
	game.series.score = [28, 17]
	game.series.last_result = {"type": "incomplete"}
	game.world.phase = game.World.Phase.DEAD
	_key(game, KEY_ENTER)
	game._render()
	for frame in 12:
		await process_frame

	var overlay = game.pres.overlay
	var vote = game.rematch
	var panel: Control = vote.layer.get_child(0)
	var panel_rect := panel.get_global_rect()
	var scorebug_rect: Rect2 = overlay.bug.get_global_rect()
	var viewport := root.get_visible_rect()
	check(game.series.is_final() and game.postgame == null, "the scorebug is in the final hold")
	check(overlay.bug.is_visible_in_tree() and overlay.clock_l.text == "FINAL"
		and overlay.team_score[0].text == "28" and overlay.team_score[1].text == "17",
		"FINAL shows both scores")
	check(vote.layer.visible and vote.title.text == "REMATCH?", "the rematch vote is open")
	check(viewport.encloses(panel_rect) and viewport.encloses(scorebug_rect)
		and not scorebug_rect.intersects(panel_rect), "the rematch panel and scorebug both fit without overlap")
	if panel_rect.end.x > scorebug_rect.position.x:
		check(panel_rect.end.y < scorebug_rect.position.y, "the panel clears the scorebug on a narrow viewport")
	else:
		check(is_equal_approx(panel_rect.end.y, viewport.end.y - 18.0), "the panel keeps its bottom margin when it fits")
	await capture("rematch-final-score")
	finish()

func _key(game, code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
