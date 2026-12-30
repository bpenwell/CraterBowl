extends "res://tests/flow/segment.gd"
## #855: the real lobby key changes a position preference independently of ready.

func setup() -> void:
	var port := PortPick.free_port(30000, 49999)
	var code: String = main._host_game(port, {"size": 3, "advertise": "127.0.0.1"})
	check(not code.is_empty(), "the private lobby opened")

func steps() -> Array:
	return [[2, _choose_role]]

func _choose_role() -> void:
	if main.net == null:
		return
	check(main.lobby.role_preference(1) == "Any", "the host starts at Any")
	flow._key(KEY_ENTER)
	flow._key(KEY_V)
	check(main.lobby.role_preference(1) == "QB" and main.lobby.players[1]["ready"],
		"the lobby input selects QB and retains ready")
	flow._key(KEY_V)
	check(main.lobby.role_preference(1) == "WR", "the next lobby input selects WR")
	flow._key(KEY_M)
	flow._key(KEY_M)
	flow._key(KEY_V)
	check(main.lobby.settings["mode"] == "duel" and main.lobby.role_preference(1) == "Any",
		"1v1 Catching clears the role and ignores the preference input")
	main.net.peer.close()
	main.net.queue_free()
	main.net = null
	main.lobby = main.Lobby.new()
