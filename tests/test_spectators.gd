extends "res://tests/test_case.gd"
## #867: a viewer occupies a separate place and the welcome never grants an athlete.

const Lobby := preload("res://src/net/lobby.gd")
const NetSession := preload("res://src/net/net_session.gd")
const Spectators := preload("res://src/net/spectators.gd")
const Protocol := preload("res://src/net/protocol.gd")

class RecordingClient extends NetSession:
	var packets := []

	func _send(_target: int, msg: Dictionary, _reliable: bool) -> void:
		packets.append(msg)

func test_direct_lobby_has_four_viewer_places_across_start() -> void:
	var lobby := Lobby.new()
	var viewers := Spectators.new()
	for id in range(2, 6):
		assert_eq(viewers.admit(id, lobby), "")
	assert_eq(viewers.start_waiting(), [2, 3, 4, 5])
	assert_eq(viewers.start_waiting(), [], "a refresh does not welcome viewers again")
	assert_eq(viewers.admit(6, lobby), "Spectator places are full")
	viewers.remove(3)
	assert_true(not viewers.has(3), "disconnect frees the place")
	assert_eq(viewers.admit(6, lobby), "")
	assert_eq(viewers.start_waiting(), [6])
	assert_true(lobby.players.is_empty(), "viewer admission never touches lobby player slots")

func test_matchmade_and_lobbyless_sessions_refuse_viewers() -> void:
	var lobby := Lobby.new()
	lobby.expected = 2
	var viewers := Spectators.new()
	assert_true(viewers.admit(2, lobby).contains("direct-hosted"))
	assert_true(viewers.admit(2, null).contains("direct-hosted"))
	assert_true(not viewers.has(2), "a refused peer is never admitted to the spectator feed")

func test_spectator_welcome_requires_no_athlete_and_blocks_client_input() -> void:
	var client := RecordingClient.new()
	client.mode = NetSession.Mode.CLIENT
	var packet := {"k": "welcome", "watch": true, "aid": -1, "size": 5, "mode": "classic", "v": Protocol.VERSION}
	client._on_packet(1, var_to_bytes(packet))
	assert_true(not client.watching, "a player join never falls back to viewer")
	client._watch_requested = true
	packet["aid"] = 3
	client._on_packet(1, var_to_bytes(packet))
	assert_true(not client.watching, "a viewer welcome cannot assign an athlete")
	packet["aid"] = -1
	client._on_packet(1, var_to_bytes(packet))
	assert_true(client.watching)
	assert_eq(client.my_athlete, -1)
	assert_eq(client.host_athletes, 10)
	client.send_input(Vector2.RIGHT, true)
	client.send_action({"a": "snap"})
	client.send_lobby_action({"a": "ready"})
	assert_eq(client.packets, [], "a viewer produces no player packets")
	client.free()
