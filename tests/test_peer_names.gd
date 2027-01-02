extends "res://tests/test_case.gd"
## #973: a client's display name rides in its `hello`; the host cleans it with Lobby.clean_name (the same
## rules as a lobby `name` action) and names the peer by it, in the lobby and when seated after kickoff
## (src/net/peer_names.gd). Junk (empty, control characters only, over 120 characters, reserved) falls back.
## The two-machine path (a mid-match joiner named on the host and on another client): tests/net_late_join.gd.

const P := preload("res://src/net/protocol.gd")
const NetSession := preload("res://src/net/net_session.gd")
const Lobby := preload("res://src/net/lobby.gd")

## A session whose sends are recorded instead of going over ENet.
class Recording extends NetSession:
	var sent: Array = []
	func _send(target: int, msg: Dictionary, _reliable: bool) -> void:
		sent.append([target, msg])

func _host() -> Recording:
	var host := Recording.new()
	host.mode = NetSession.Mode.SERVER
	host.assign_fn = func(_peer): return 3
	host.release_fn = func(_peer): pass
	return host

func _hello(host, id: int, display_name) -> void:
	var h := P.hello(host.protocol_version)
	h["n"] = display_name
	host._on_peer_connected(id)
	host._on_packet(id, var_to_bytes(h))

func test_clean_name_keeps_a_real_name_and_drops_junk() -> void:
	assert_eq(Lobby.clean_name("Rookie"), "Rookie")
	assert_eq(Lobby.clean_name("  Mia  "), "Mia", "trimmed")
	assert_eq(Lobby.clean_name("ABCDEFGHIJKLMNOPQRST"), "ABCDEFGHIJKLMNOP", "cut to 16")
	assert_eq(Lobby.clean_name("Ro\u0000ok\u0007ie\u200b\u202e"), "Rookie", "control, invisible and direction marks removed")
	assert_eq(Lobby.clean_name("Ann|QB"), "AnnQB", "no `|`, the leaderboard's separator")
	for junk in ["", "   ", "\u0007\u0000\u001b\u202e", "X", "You", "bot", "HOST", "A".repeat(121), 42, null, ["Ann"]]:
		assert_eq(Lobby.clean_name(junk), "", "nothing usable in %s" % str(junk).left(24))

func test_client_hello_carries_its_name() -> void:
	assert_eq(P.hello(7, "Ann")["n"], "Ann")
	var client := Recording.new()
	client.mode = NetSession.Mode.CLIENT
	client.names.mine = "Ann"
	client._say_hello()
	assert_eq(client.sent.size(), 1)
	assert_eq(client.sent[0][1].get("n"), "Ann", "the hello announces our display name")
	client.free()

func test_hello_name_names_a_peer_seated_mid_match() -> void:
	var host := _host()
	_hello(host, 2, " Ro\u0007okie ")
	assert_eq(host.peer_athlete.get(2), 3, "seated at once (no lobby)")
	assert_eq(host.names.name_of(2, "P2"), "Rookie", "named by the cleaned name in its hello")
	_hello(host, 4, "\u0000\u001b")
	_hello(host, 5, {"n": "Ann"})
	assert_eq(host.names.name_of(4, "P4"), "P4", "a name of control characters only leaves the fallback")
	assert_eq(host.names.name_of(5, "P5"), "P5", "so does a name that isn't a string")
	host._on_peer_disconnected(2)
	assert_eq(host.names.name_of(2, "P2"), "P2", "forgotten when it leaves")
	host.free()

func test_hello_name_seeds_the_lobby() -> void:
	var host := _host()
	host.lobby_mode = true
	host.lobby = Lobby.new()
	host.lobby.add(1, "Host")
	_hello(host, 2, "Mia")
	_hello(host, 3, "bot")
	assert_eq(host.lobby.players[2]["name"], "Mia", "a lobby joiner is named from its hello")
	assert_eq(host.lobby.players[3]["name"], "Player 3", "a reserved name leaves the lobby's default")
	assert_true(not host.lobby.set_name(2, "\u202e\u0007"), "a lobby `name` action goes through the same clean")
	assert_true(host.lobby.set_name(2, "Mia|2") and host.lobby.players[2]["name"] == "Mia2", "and loses its `|`")
	host.free()
