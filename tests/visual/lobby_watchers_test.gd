extends "res://tests/visual/harness.gd"
## #898: the host's private lobby counts the viewer places taken. A bare player and a bare spectator
## join the real main scene's 3v3 lobby over ENet; the host's lobby screen and the player's mirror of
## the lobby state both read `Watching: 1/4` (`lobby-host-watching`), and both drop back to 0/4 once
## the spectator hangs up. The two-process version (separate host, player and viewer) runs in
## net_test.sh through tests/net_client.gd.

const NetSession := preload("res://src/net/net_session.gd")
const Lobby := preload("res://src/net/lobby.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)   # nobody readies: the lobby stays open
	var port := PortPick.free_port(30000, 48999)
	check(game._host_game(port, {"size": 3, "advertise": "127.0.0.1"}) != "", "private 3v3 lobby opens")
	if not game.is_server():
		await finish()
		return
	game.lobby.code = "ABCDE-FGHJK"
	game.lobby.set_name(1, "Coach")
	var mirror := Lobby.new()   # the player's lobby, fed only by the host's lobby state
	var player := NetSession.new()
	root.add_child(player)
	player.lobby_received.connect(func(st): mirror.from_dict(st))
	var viewer := NetSession.new()
	root.add_child(viewer)
	check(player.join("127.0.0.1", port) == OK and viewer.join("127.0.0.1", port, true) == OK, "a player and a spectator connect")
	var hud: Label = game.hud
	check(await _until(func(): return game.lobby.players.size() == 2 and mirror.watchers == 1 and hud.text.contains("Watching: 1/4")),
		"the host's lobby counts the viewer: %s" % hud.text.c_escape())
	for id in game.lobby.players:
		if id != 1:
			game.lobby.set_name(id, "Rookie")
	game.net.broadcast_lobby(game.lobby.to_dict())
	check(await _until(func(): return mirror.summary(true).contains("Rookie") and mirror.summary(true).contains("2/6 players | Watching: 1/4")),
		"the player's lobby shows the same count: %s" % mirror.summary(true).c_escape())
	check(not game.lobby.players.has(viewer.api.get_unique_id()), "the viewer holds a place, not a seat")
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(20.0, 12.0, -10.0)
	camera.look_at(Vector3(20.0, 1.0, -34.0))
	camera.make_current()
	await _frames(8)
	await capture("lobby-host-watching")

	viewer.peer.close()
	check(await _until(func(): return hud.text.contains("Watching: 0/4") and mirror.summary().contains("Watching: 0/4")),
		"the spectator leaves: the host and the player read 0/4: %s" % hud.text.c_escape())
	player.peer.close()
	game.net.peer.close()
	await finish()

func _until(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 15000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return predicate.call()

func _frames(count: int) -> void:
	for _i in count:
		await process_frame
