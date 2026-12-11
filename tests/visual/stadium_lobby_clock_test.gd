extends "res://tests/visual/harness.gd"
## #75: private lobby screens stay in lobby mode until the host starts the match.

const NetSession := preload("res://src/net/net_session.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var port := 30000 + (Time.get_ticks_usec() + OS.get_process_id() * 7) % 20000
	game._host_game(port, {"advertise": "127.0.0.1"})
	check(game.is_server() and game.in_lobby(), "private match lobby is open")
	check(game.lobby.settings["quarters"], "lobby plays quarters by default (#130)")
	check(game.lobby.set_setting(game.LOCAL_PLAYER, "quarter_minutes", 3), "host selects three-minute quarters")
	await _refresh()
	var board = game.pres.stadium.jumbotron
	check(board.message.is_visible_in_tree() and board.message.text == "PRIVATE MATCH LOBBY"
		and not board.match_rows.visible, "stadium screens show only the lobby title")
	await capture("stadium-screen-private-lobby")

	var client := NetSession.new()
	root.add_child(client)
	check(client.join("127.0.0.1", port) == OK, "second player connects")
	for frame in 180:
		if game.lobby.players.size() == 2:
			break
		await physics_frame
	if game.lobby.players.size() != 2:
		check(false, "second player arrived in the lobby")
		finish()
		return
	for id in game.lobby.players:
		game.lobby.set_ready(id, true)
	game._start_from_lobby()
	await _refresh()
	check(not game.in_lobby(), "host started the match")
	board = game.pres.stadium.jumbotron
	check(board.match_rows.is_visible_in_tree() and not board.message.visible, "stadium screens switch to the match")
	check(board.team_codes[0].text == "HEL" and board.team_codes[1].text == "NEB"
		and board.scores[0].text == "0" and board.scores[1].text == "0", "stadium screens show both teams at zero")
	check(board.clock.text == "Q1 3:00", "stadium screens show the selected quarter length")
	await capture("stadium-screen-quarter-clock")
	finish()

func _refresh() -> void:
	for frame in 5:
		await process_frame
