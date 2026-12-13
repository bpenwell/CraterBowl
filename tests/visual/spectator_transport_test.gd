extends "res://tests/visual/harness.gd"
## #867: fill a real 7v7 host through ENet and verify the separate, read-only viewer feed.

const NetSession := preload("res://src/net/net_session.gd")
const PLAY := {"name": "Viewer Drawn", "kind": "pass", "formation": 1,
	"routes": {1: [Vector2(0, 6), Vector2(5, 9)], 2: "GO"}}

var game
var port: int
var players: Array[NetSession] = []
var viewers: Array[NetSession] = []
var diagnostic: Label

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_next = false
	port = 30000 + port_rng.randi() % 19000
	check(game._host_game(port, {"size": 7, "advertise": "127.0.0.1"}) != "", "a direct 7v7 lobby opens")
	if not game.is_server():
		await finish()
		return
	game.lobby.code = game.InviteCode.encode("127.0.0.1", 24565)
	_add_diagnostic()
	# Keep the comparison independent of how many frames the network waits took.
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(20.0, 12.0, -10.0)
	camera.look_at(Vector3(20.0, 1.0, -34.0))
	camera.make_current()
	var supported: bool = "spectators" in game.net
	check(supported, "the host supports seatless viewer connections")
	for _i in 5:
		players.append(_join(false))
	if supported:
		await _fill_viewer_places()

	for _i in 8:
		players.append(_join(false))
	check(await _until(func(): return game.lobby.players.size() == 14), "all 14 athlete seats are available")
	diagnostic.text = "Transport test\nLobby players: %d/14\nViewer connections: %d/4" % [
		game.lobby.players.size(), viewers.size()]
	await capture("full-lobby-with-viewers")

	for player in players:
		player.send_lobby_action({"a": "ready"})
	var ready := InputEventKey.new()
	ready.keycode = KEY_ENTER
	ready.pressed = true
	game._unhandled_key_input(ready)
	check(await _until(func(): return game.net.peer_athlete.size() == 13), "players start with the observers connected")
	if supported:
		await _verify_live_viewers()
	game.set_physics_process(false)
	game.play_picker_open = false
	game.world.call_play("Mesh")
	game._render()
	for view in game.views:
		view.interpolate(1.0)
	await _frames(12)
	diagnostic.text = "Transport test\nSeated clients: %d/13\nViewers receiving snapshots: %d/4" % [
		game.net.peer_athlete.size(), viewers.filter(func(viewer): return viewer.last_snapshot_tick >= 0).size()]
	await capture("live-match-viewer-feed")
	if supported:
		players[0].peer.close()
		viewers.back().peer.close()
		check(await _until(func(): return game.net.peer_athlete.size() == 12 and game.net.spectators.viewing.size() == 3),
			"the host frees both connections when a player and viewer leave together")
	await finish()

func _fill_viewer_places() -> void:
	for _i in 4:
		var viewer := _join(true)
		viewer.lobby_received.connect(func(state): viewer.set_meta("received_lobby", state["phase"] == 0))
		viewers.append(viewer)
	check(await _until(func(): return viewers.all(func(viewer): return viewer.get_meta("received_lobby", false))),
		"all four viewers receive the waiting lobby")
	var refused := _join(true)
	check(await _until(func(): return refused.refused_reason != ""), "a fifth viewer gets a reason")
	check(refused.refused_reason == "Spectator places are full", "the refusal identifies viewer capacity")
	check(await _until(func(): return refused.peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED),
		"the refused peer disconnects before the remaining players join")

	game.set_physics_process(false)
	viewers[0]._send(1, {"k": "lact", "act": {"a": "ready"}}, true)
	await _frames(12)
	check(game.net.take_lobby_actions().is_empty(), "the host does not queue a viewer's ready action")
	game.set_physics_process(true)

func _verify_live_viewers() -> void:
	check(await _until(func(): return viewers.all(func(viewer): return viewer.last_snapshot_tick >= 0)),
		"all four viewers receive live snapshots")
	check(viewers.all(func(viewer): return viewer.get("watching") and viewer.my_athlete == -1),
		"the viewers keep their seatless welcome")
	check(viewers.all(func(viewer): return viewer.api.get_peers() == PackedInt32Array([1])),
		"only the host is a peer in a viewer's session")
	game.set_physics_process(false)
	var viewer := viewers[0]
	viewer._send(1, {"k": "act", "act": {"a": "snap"}}, true)
	viewer._send(1, {"k": "in", "seq": 1, "dir": Vector2.RIGHT}, true)
	await _frames(12)
	check(game.net.take_actions().is_empty() and game.net._input_queues.is_empty(),
		"viewer play and movement packets leave the host player queues empty")
	game.set_physics_process(true)

	check(game.world.call_custom_play(PLAY), "the host calls a drawn play")
	viewer.peer.close()
	viewers.pop_front()
	check(await _until(func(): return game.net.spectators.viewing.size() == 3), "disconnect frees a viewer place")
	var late := _join(true)
	late.event_received.connect(func(kind, payload):
		if kind == "custom_call" and payload.get("o", {}).get("name") == "Viewer Drawn":
			late.set_meta("caught_up", true))
	viewers.append(late)
	check(await _until(func(): return late.last_snapshot_tick >= 0 and late.get_meta("caught_up", false)),
		"a late viewer gets the current drawn play and live snapshots")

func _join(watch: bool) -> NetSession:
	var client := NetSession.new()
	root.add_child(client)
	var args := ["127.0.0.1", port]
	if watch:
		args.append(true)
	check(client.callv("join", args) == OK, "viewer connection opens" if watch else "player connection opens")
	return client

func _until(predicate: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 15000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return predicate.call()

func _frames(count: int) -> void:
	for _i in count:
		await process_frame

func _add_diagnostic() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 100
	root.add_child(layer)
	diagnostic = Label.new()
	diagnostic.position = Vector2(24, 160)
	diagnostic.add_theme_font_size_override("font_size", 22)
	diagnostic.add_theme_color_override("font_outline_color", Color.BLACK)
	diagnostic.add_theme_constant_override("outline_size", 8)
	layer.add_child(diagnostic)
