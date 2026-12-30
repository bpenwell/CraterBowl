extends "res://tests/visual/harness.gd"
## #317: a lobby host from before the version handshake (#165) seats every joiner in its lobby on
## connect and sends `lobby` state with no version `v`; its `welcome` only comes at kickoff. The
## client must refuse it off that first lobby state: the join screen says "This server runs an older
## Crater Bowl (...)", the lobby is never shown and the joiner never readies up.
## On a base tree without the lobby check the joiner sits (readied) in the old host's lobby.

const NetSession := preload("res://src/net/net_session.gd")
const Lobby := preload("res://src/net/lobby.gd")

## A pre-#165 lobby host: no hello wait, and neither `lobby` nor `welcome` carries `v`.
class OldLobbyHost extends NetSession:
	func _on_peer_connected(id: int) -> void:
		_admit(id)
	func _send(target: int, msg: Dictionary, reliable: bool) -> void:
		if msg.get("k") in ["lobby", "welcome"]:
			msg = msg.duplicate()
			msg.erase("v")
		super._send(target, msg, reliable)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var port := PortPick.free_port(34000, 35999)
	var host := OldLobbyHost.new()
	host.name = "OldLobbyHost"
	root.add_child(host)
	check(host.host(port, func(_p): return -1, func(_p): pass) == OK, "old lobby host listening on %d" % port)
	var lobby := Lobby.new()
	host.lobby = lobby
	host.lobby_mode = true
	host.lobby_changed.connect(func(): host.broadcast_lobby(lobby.to_dict()))

	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game._join_game("127.0.0.1", port, {"auto_ready": true})
	var ours: int = game.net.protocol_version
	for frame in 300:
		await process_frame
		if game.net.refused_reason != "":
			break
	for frame in 30:   # anything the client would still send (name, ready) reaches the host
		await process_frame
	var want := "This server runs an older Crater Bowl (server is an older build, you have v%d)" % ours
	check(game.net.refused_reason == want, "joiner refused the old host's lobby state: '%s'" % game.net.refused_reason)
	check(game.net.version_refused, "counts as a version refusal")
	check(lobby.phase == Lobby.Phase.LOBBY, "refused in the lobby, before any kickoff")
	check(host.take_lobby_actions().is_empty(), "joiner never sent a lobby action (no name, no ready)")
	check(game.in_lobby() and game.hud.visible and game.hud.text.contains("COULDN'T JOIN") and game.hud.text.contains(want), "join screen shows why")
	check(not game.hud.text.contains("bigger match"), "no capacity hint for a version mismatch")
	await capture("old-lobby-host-refused")
	finish()
