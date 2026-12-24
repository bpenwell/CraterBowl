extends SceneTree
## #856, one process: the real main scene hosts a private 3v3 lobby and five bare NetSession
## clients join it over ENet. Each client picks the seat its pick key would ask for (the next open
## one in its own mirror of the lobby state, as main.lobby_key does) and the host picks with its
## real F key. That leaves one open seat. Two clients then ask for it in the same frame; the host
## drains both in one lobby step, so the first request it queued must win and the other client keep
## its seat with a refusal note in its mirror. At kickoff every welcome lands on the picked seat.
## Run: godot --headless -s res://tests/net_lobby_seats.gd -- --port=N (net_test.sh does).

const NetSession := preload("res://src/net/net_session.gd")
const Lobby := preload("res://src/net/lobby.gd")
const LobbySeats := preload("res://src/net/lobby_seats.gd")

var main
var clients: Array[NetSession] = []
var mirrors: Array[Lobby] = []   # each client's lobby, fed only by the host's lobby state
var ok := true

func _initialize() -> void:
	_run.call_deferred()

func check(cond: bool, msg: String) -> void:
	print(("NET OK " if cond else "NET FAIL ") + msg)
	ok = ok and cond

func _run() -> void:
	var port := 32000 + randi() % 16000
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--port="):
			port = int(a.get_slice("=", 1))
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	current_scene = main
	main.set_physics_process(false)   # the test steps the host's lobby itself (main._step_lobby)
	await process_frame
	check(main._host_game(port, {"size": 3, "advertise": "127.0.0.1"}) != "", "the host opens a private 3v3 lobby")
	main.lobby.set_name(1, "Host")
	for i in 5:
		var c := NetSession.new()
		var mirror := Lobby.new()
		root.add_child(c)
		c.lobby_received.connect(func(st): mirror.from_dict(st))
		c.join("127.0.0.1", port)
		clients.append(c)
		mirrors.append(mirror)
	if not await _until(func(): return main.lobby.players.size() == 6 and mirrors.all(func(m): return m.players.size() == 6)):
		check(false, "five clients join the lobby (%d players)" % main.lobby.players.size())
		await _done()
		return
	for i in 5:
		clients[i].send_lobby_action({"a": "name", "n": "C%d" % i})
	await _step(func(): return mirrors.all(func(m): return m.players.get(_id(4), {}).get("name") == "C4"))

	main._unhandled_key_input(_key(KEY_F))
	await _step(func(): return LobbySeats.seat_of(mirrors[0], 1) == 0)
	check(LobbySeats.seat_of(main.lobby, 1) == 0 and LobbySeats.text(mirrors[0], _id(0)).contains("HOME seats | QB/LB: Host · WR/CB 1: open"),
		"the host's F key takes HOME QB/LB and every client's lobby shows it held")
	# C0, C1, C2 and C4 each take the next open seat their own mirror shows: 1, 2, 7, 8.
	for i in [0, 1, 2, 4]:
		var seat := LobbySeats.next_open(mirrors[i], _id(i))
		clients[i].send_lobby_action({"a": "slot", "s": seat})
		await _step(func(): return mirrors.all(func(m): return LobbySeats.seat_of(m, _id(i)) == seat))
	check([1, 2, 7, 8].all(func(s): return LobbySeats.holder(main.lobby, s) >= 0),
		"four clients pick seats 1, 2, 7, 8 through the host")
	var text := LobbySeats.text(mirrors[3], _id(3))
	check(text.contains("HOME seats | QB/LB: Host · WR/CB 1: C0 · WR/CB 2: C1") and text.contains("AWAY seats | QB/LB: C2 · WR/CB 1: C4 · WR/CB 2: open"),
		"a client's lobby shows the held seats and the last open one: %s" % text.replace("\n", " | "))
	check(LobbySeats.next_open(mirrors[3], _id(3)) == 9 and LobbySeats.next_open(mirrors[4], _id(4)) == 9,
		"C3 (Auto) and C4 (AWAY WR/CB 1) would both ask for the last open seat 9")

	# The race: both requests reach the host before its next lobby step.
	clients[3].send_lobby_action({"a": "slot", "s": 9})
	clients[4].send_lobby_action({"a": "slot", "s": 9})
	await _until(func(): return main.net.lobby_actions.size() == 2)
	check(main.net.lobby_actions.size() == 2, "both requests for seat 9 are queued for one lobby step")
	var first: int = main.net.lobby_actions[0][0] if main.net.lobby_actions.size() == 2 else -1
	var loser := _id(4) if first == _id(3) else _id(3)
	var loser_seat := LobbySeats.seat_of(main.lobby, loser)
	await _step(func(): return mirrors.all(func(m): return LobbySeats.holder(m, 9) == first))
	var winner_name: String = main.lobby.players.get(first, {}).get("name", "?")
	var note := "AWAY WR/CB 2 is taken: %s got it first. You keep %s." % [winner_name, LobbySeats.label(loser_seat)]
	check(LobbySeats.holder(main.lobby, 9) == first, "the first request the host processed (%s) gets seat 9" % winner_name)
	check(LobbySeats.seat_of(main.lobby, loser) == loser_seat, "the other player keeps %s" % LobbySeats.label(loser_seat))
	var loser_view := LobbySeats.text(mirrors[clients.find(_client(loser))], loser)
	check(loser_view.contains(note), "the refused client's lobby says why: %s" % loser_view.get_slice("\n", 3))
	check(not LobbySeats.text(mirrors[clients.find(_client(first))], first).contains("is taken"), "the winner sees no refusal")

	var expected := {}   # player id -> roster slot their seat maps to (3 slots per team)
	for id in main.lobby.players:
		var seat := LobbySeats.seat_of(main.lobby, id)
		if seat != LobbySeats.AUTO:
			expected[id] = seat / LobbySeats.STRIDE * 3 + seat % LobbySeats.STRIDE
	main._unhandled_key_input(_key(KEY_ENTER))
	for c in clients:
		c.send_lobby_action({"a": "ready"})
	await _step(func(): return clients.all(func(c): return c.my_athlete >= 0))
	check(clients.all(func(c): return c.my_athlete >= 0), "everyone readied, the match started and all five clients were welcomed")
	check(expected.keys().all(func(id): return main.roster.slot_of_player(id) == expected[id]),
		"every picker is on their seat at kickoff (%s)" % str(expected))
	check(clients.all(func(c): return main.roster.athlete_of(c.api.get_unique_id()) == c.my_athlete)
		and main.my_id == main.roster.athlete_of(1), "each welcome is the athlete the host seated that player on")
	await _done()

## The host drains its lobby actions (as its physics tick does) until `cond` holds on the clients.
func _step(cond: Callable) -> void:
	await _until(func():
		main._step_lobby()
		return cond.call())

func _until(cond: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 15_000
	while not cond.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return cond.call()

func _id(i: int) -> int:
	return clients[i].api.get_unique_id()

func _client(id: int) -> NetSession:
	for c in clients:
		if c.api.get_unique_id() == id:
			return c
	return null

func _key(code: int) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.pressed = true
	return e

func _done() -> void:
	await load("res://tests/audio_drain.gd").quiet(self)
	print("NET LOBBY SEATS " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
