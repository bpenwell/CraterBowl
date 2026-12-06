extends "res://tests/test_case.gd"
## #55: a flooding peer can't grow the host's action queues or tie up the matchmaker. Each caps a
## peer's messages per second (src/net/rate_limit.gd) and drops the rest; other peers and the next
## second are unaffected. The fakes stub the clock and the socket, so floods land in one instant.

const NetSession := preload("res://src/net/net_session.gd")
const Lobby := preload("res://src/net/lobby.gd")
const MMServer := preload("res://src/net/mm_server.gd")
const CAP: int = NetSession.ACTION_RATE_MAX

class Host extends NetSession:
	var clock := 0.0
	func _send(_target: int, _msg: Dictionary, _reliable: bool) -> void:
		pass
	func _now() -> float:
		return clock

class FakeMM extends "res://src/net/mm_server.gd":
	var clock := 0.0
	var sent := []   # [peer id, message]
	func _now() -> float:
		return clock
	func _send(id: int, msg: Dictionary) -> void:
		sent.append([id, msg])
	func replies(id: int) -> int:
		return sent.filter(func(s): return s[0] == id).size()

func _host() -> Host:
	var h := Host.new()
	h.mode = NetSession.Mode.SERVER
	h.set_assignment(2, 0)
	h.set_assignment(3, 1)
	return h

func _act(h: Host, peer: int, n: int) -> void:
	for i in n:
		h._on_packet(peer, var_to_bytes({"k": "act", "act": {"a": "snap"}}))

func _lact(h: Host, peer: int, n: int) -> void:
	for i in n:
		h._on_packet(peer, var_to_bytes({"k": "lact", "act": {"a": "ready"}}))

func test_cap_is_well_above_a_real_client() -> void:
	# A client sends one action per key press or click (echoes ignored) and 4 lobby actions on joining.
	assert_true(CAP >= 20, "the action cap leaves room for a button masher")
	assert_true(MMServer.RATE_MAX >= 10, "the matchmaker cap is 10x a real client's ~1 packet/s")

func test_action_flood_queues_only_the_cap() -> void:
	var h := _host()
	_act(h, 2, CAP + 50)
	_act(h, 3, 2)
	var queued := h.take_actions()
	assert_eq(queued.filter(func(a): return a[0] == 2).size(), CAP, "the flooder queues only CAP actions in a second")
	assert_eq(queued.filter(func(a): return a[0] == 3).size(), 2, "another peer is not limited by the flood")
	h.clock = 0.99
	_act(h, 2, 1)
	assert_eq(h.take_actions().size(), 0, "still the same second: dropped")
	h.clock = 1.0
	_act(h, 2, CAP + 1)
	assert_eq(h.take_actions().size(), CAP, "the next second has a fresh budget")
	h.free()

func test_lobby_action_flood_queues_only_the_cap() -> void:
	var h := _host()
	h.lobby = Lobby.new()
	h.lobby.add(4)
	_lact(h, 4, CAP + 50)
	assert_eq(h.take_lobby_actions().size(), CAP, "the flooder queues only CAP lobby actions in a second")
	h.clock = 1.0
	_lact(h, 4, 1)
	assert_eq(h.take_lobby_actions().size(), 1, "the next second has a fresh budget")
	# The host drains lobby actions only while the lobby is open, so later ones would never leave the queue.
	h.lobby.phase = Lobby.Phase.IN_GAME
	h.clock = 2.0
	_lact(h, 4, 5)
	assert_eq(h.take_lobby_actions().size(), 0, "no lobby actions are queued once the match started")
	h.free()

func test_matchmaker_flood_is_capped_and_others_are_served() -> void:
	var s := FakeMM.new()
	for i in MMServer.RATE_MAX + 50:
		s._on_packet(5, var_to_bytes({"k": "list"}))
	assert_eq(s.replies(5), MMServer.RATE_MAX, "the flooder gets RATE_MAX answers in a second")
	s._on_packet(6, var_to_bytes({"k": "list"}))
	assert_eq(s.replies(6), 1, "another client is still answered mid-flood")
	s._on_packet(7, var_to_bytes({"k": "enq", "mode": "casual", "size": 3, "v": s.protocol_version}))
	assert_eq(s.mm.queue.size(), 1, "and can still queue")
	s.clock = 1.0
	s._on_packet(5, var_to_bytes({"k": "list"}))
	assert_eq(s.replies(5), MMServer.RATE_MAX + 1, "the flooder is answered again the next second")
	s.free()
