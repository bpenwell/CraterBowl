extends SceneTree
## #863, one process over real ENet: the main scene hosts a match with no lobby and three bare
## NetSessions take seats (A and C on one team, B with the host). Asserts the host's routing (team
## lines reach only the sender's team, all lines everyone, the sender always gets the echo), the trust
## boundary (a spoofed `by`, a client's `tc_line`, oversize, empty, wrongly typed and over-rate lines are
## dropped, control characters are stripped), the host mute (nobody hears the sender, not even an echo)
## and the host's local mute (only the host's own log hides the sender).
## Ordering: ENet's reliable channel keeps each peer's packets in order, so a peer that has the host's
## later marker line and not an earlier line never got the earlier one.
## Run: godot --headless -s res://tests/net_text_chat.gd -- --port=N --no-kickoff

const NetSession := preload("res://src/net/net_session.gd")
const Net := preload("res://src/net/text_chat_net.gd")

var host
var clients: Array = []   # [A, B, C]
var heard: Array = []     # per client: [[by, who, text, all], ...]
var ok := true
var _markers := 0

func check(cond: bool, msg: String) -> void:
	print(("  NET OK   " if cond else "  NET FAIL ") + msg)
	ok = ok and cond

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var port := 29000 + randi() % 3000
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--port="):
			port = int(a.get_slice("=", 1))
	host = load("res://scenes/main.tscn").instantiate()
	root.add_child(host)
	current_scene = host
	host.set_physics_process(false)
	host._host_game(port, {"no_lobby": true})
	check(host.is_server(), "the match listens over ENet")
	for i in 3:
		var c := NetSession.new()
		root.add_child(c)
		heard.append([])
		var mine: Array = heard[i]
		c.text_chat.received.connect(func(by, who, text, all): mine.append([by, who, text, all]))
		c.join("127.0.0.1", port)
		clients.append(c)
		if not await _until(func(): return c.my_athlete >= 0):
			check(false, "client %d is seated" % i)
			_end()
			return
	await _routing()
	await _trust_boundary()
	await _mutes()
	_end()

func _routing() -> void:
	var a = clients[0]
	var team := [_team(0), _team(1), _team(2), host.world.get_athlete(host.my_id).team]
	check(team[0] == team[2] and team[1] == team[3] and team[0] != team[1], "A and C share a team, B sits with the host: %s" % [team])
	a.text_chat.send("team hello", false)
	await _marker()
	var line := [a.my_athlete, _name(0), "team hello", false]
	check(heard[0].has(line) and heard[2].has(line), "a team line reaches the sender (echo) and the teammate, named by the host")
	check(not _heard(1, "team hello") and not _host_heard("team hello"), "the other team (a client and the host) never gets it")
	clients[1].text_chat.send("all hello", true)
	await _marker()
	check(_heard(0, "all hello") and _heard(1, "all hello") and _heard(2, "all hello") and _host_heard("ALL · %s: all hello" % _name(1)),
		"an all line reaches every client and the host")

func _trust_boundary() -> void:
	await create_timer(1.2).timeout   # a fresh rate window: A's team line above counted in the last one
	var a = clients[0]
	var b = clients[1]
	a._send(1, {"k": "tc", "t": "spoofed", "all": true, "by": b.my_athlete, "n": _name(1)}, true)
	a._send(1, {"k": "tc_line", "by": b.my_athlete, "n": _name(1), "t": "fake line", "all": true}, true)
	a.text_chat.send("x".repeat(Net.MAX_LEN + 1), true)
	a.text_chat.send("   ", true)
	a._send(1, {"k": "tc", "t": "not a bool", "all": 1}, true)
	a._send(1, {"k": "tc", "t": 7, "all": true}, true)
	a.text_chat.send("bell\u0007 and\u202e mark", true)
	await _marker()
	check(heard[1].has([a.my_athlete, _name(0), "spoofed", true]), "a spoofed `by` is ignored: the host names the real sender")
	check(not _heard(1, "fake line") and not _host_heard("fake line"), "a client's tc_line is never relayed")
	check(not heard[1].any(func(l): return l[2].begins_with("xxx")), "a line over %d characters is dropped" % Net.MAX_LEN)
	check(heard[1].all(func(l): return l[2] != "" and l[2] != "not a bool"), "empty and wrongly typed lines are dropped")
	check(_heard(1, "bell and mark"), "control and direction-override characters are stripped")
	check(Net.clean("x".repeat(Net.MAX_LEN)) != "" and Net.clean(null) == "", "a full-length line passes; a non-string doesn't")
	var c = clients[2]
	for i in 6:
		c.text_chat.send("flood %d" % i, true)
	await _marker()
	var floods: int = heard[1].filter(func(l): return l[2].begins_with("flood")).size()
	check(floods >= Net.RATE and floods <= 2 * Net.RATE, "the host caps a flood at %d lines a second (%d of 6 passed)" % [Net.RATE, floods])

func _mutes() -> void:
	var b = clients[1]
	host.text_chat._submit("/hostmute %s" % _name(1))
	check(host.text_chat.host_muted.has(_name(1).to_lower()), "the host's /hostmute marks B")
	b.text_chat.send("muted line", true)
	await _marker()
	check(not heard.any(func(h): return h.any(func(l): return l[2] == "muted line")) and not _host_heard("muted line"),
		"a host-muted sender reaches nobody, not even their own echo")
	host.text_chat._submit("/unmute %s" % _name(1))
	b.text_chat.send("back again", true)
	await _marker()
	check(_heard(0, "back again") and _heard(1, "back again"), "/unmute lets B talk again")
	await create_timer(1.2).timeout   # C used up this second's budget on the flood
	host.text_chat._submit("/mute %s" % _name(2))
	clients[2].text_chat.send("hidden from the host", true)
	await _marker()
	check(_heard(0, "hidden from the host") and _heard(2, "hidden from the host"), "a local mute doesn't stop the relay to others")
	check(not _host_heard("hidden from the host") and _host_heard("Muted %s (only for you)" % _name(2)),
		"the host's local mute hides C on the host only")

## The host says a new all line and every client hears it: everything sent before it has landed.
func _marker() -> void:
	_markers += 1
	var text := "marker %d" % _markers
	host.text_chat.say(text, true)
	if not await _until(func(): return range(3).all(func(i): return _heard(i, text))):
		check(false, "every client hears the host's %s" % text)

func _team(i: int) -> int:
	return host.world.get_athlete(clients[i].my_athlete).team

func _name(i: int) -> String:
	return "P%d" % clients[i].peer.get_unique_id()

func _heard(i: int, text: String) -> bool:
	return heard[i].any(func(l): return l[2] == text)

func _host_heard(text: String) -> bool:
	return host.text_chat.lines.any(func(l): return str(l[0]).ends_with(text))

func _until(condition: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + 15_000
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return condition.call()

func _end() -> void:
	for c in clients:
		c.peer.close()
	await load("res://tests/audio_drain.gd").quiet(self)
	print("NET TEXT CHAT " + ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
