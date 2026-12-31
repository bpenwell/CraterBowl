extends "res://tests/test_case.gd"
## #911: the sim flags a sack on its `tackle` event (`sack: true`, Tackling.is_sack) at the whistle: the
## offense's QB down behind the line (tackled, or his own dive) before any pass or kick. Stats and the
## replay's play summary read that flag, so the box score and the SACK highlight agree with the event.
## A tackle after a throw, a scramble past the line, another carrier or a play after a kick isn't one.
## A kneel isn't either (test_clock_plays.gd). Online the flag rides the host's `ev` broadcast to a
## client, whose HUD line reads it. The cue and the HUD line in the real game: tests/flow/segments/sack_cue.gd.

const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Stats := preload("res://src/sim/stats.gd")
const Replay := preload("res://src/sim/replay.gd")
const P := preload("res://src/net/protocol.gd")
const NetSession := preload("res://src/net/net_session.gd")
const RecordingHost := preload("res://tests/test_protocol_version.gd").RecordingHost
const HudLine := preload("res://src/game/play_summary.gd")
const DT := Tick.DT

var tackles: Array = []
var stats: Stats
var replay: Replay

## C, QB, RB and one DL; line of scrimmage 25. The snap reaches the QB.
func _world() -> World:
	tackles.clear()
	var w := World.new()
	w.add_athlete(0, Athlete.Role.C, Vector2(26, 20))
	w.add_athlete(0, Athlete.Role.QB, Vector2(26, 15))
	w.add_athlete(0, Athlete.Role.RB, Vector2(29, 15))
	w.add_athlete(1, Athlete.Role.DL, Vector2(45, 45))
	w.setup_formation(25.0)
	var got := tackles   # the lambda holds the array, not this test, which holds stats -> world (no ref cycle)
	w.event.connect(func(n, d):
		if n == "tackle": got.append(d))
	stats = Stats.new()
	stats.attach(w, func(_aid): return "Bot")
	replay = Replay.new()
	replay.attach(w)
	w.snap()
	_run(w, 0.5)
	return w

func _run(w: World, seconds: float) -> void:
	for i in int(round(seconds / DT)):
		w.step({}, DT)

## The DL dives into carrier `c`, standing at `at`. Returns the tackle event's data.
func _tackle(w: World, c: Athlete, at: Vector2) -> Dictionary:
	c.position = at
	var dl: Athlete = w.find_role(1, Athlete.Role.DL)
	dl.position = at + Vector2(0, 1.0)
	dl.facing = Vector2(0, -1)
	assert_true(w.tackle(dl.id), "the DL dives")
	_run(w, 0.4)
	assert_eq(tackles.size(), 1, "one tackle")
	return tackles[0] if tackles.size() == 1 else {}

func _qb(w: World) -> Athlete:
	return w.find_role(0, Athlete.Role.QB)

## The flag, the box score and the replay's tag all say the same thing. `credited`: a tackler gets the sack.
func _assert_sack(d: Dictionary, want: bool, what: String, credited := want) -> void:
	assert_eq(d.get("sack", false), want, "%s: the tackle event's sack flag (%s)" % [what, d])
	assert_eq(int(stats.total("sack")), 1 if credited else 0, "%s: Stats credits it" % what)
	assert_eq(replay.plays.size(), 1, "%s: one play recorded" % what)
	if replay.plays.size() == 1:
		assert_eq((replay.plays[0]["tags"] as Array).has("SACK"), want, "%s: the replay tags it (%s)" % [what, replay.plays[0]["summary"]])

func test_qb_tackled_behind_the_line_is_a_sack() -> void:
	var w := _world()
	assert_true(w.ball.is_held_by(_qb(w).id), "the QB has the snap")
	var d := _tackle(w, _qb(w), Vector2(26, 21))
	assert_true((d["spot"] as Vector2).y < w.los_y, "down behind the line")
	_assert_sack(d, true, "QB tackled behind the line")
	assert_true(str(replay.plays[0]["summary"]).begins_with("SACK: loss of "), replay.plays[0]["summary"])

func test_qb_down_on_his_own_dive_behind_the_line_is_a_sack() -> void:
	var w := _world()
	var qb := _qb(w)
	qb.position = Vector2(26, 18)
	qb.facing = Vector2(0, 1)
	assert_true(w.tackle(qb.id), "the QB dives")
	_run(w, 1.0)
	assert_eq(tackles.size(), 1, "down where he landed")
	var d: Dictionary = tackles[0] if tackles.size() == 1 else {}
	assert_eq(int(d.get("by", 0)), -1, "no tackler")
	_assert_sack(d, true, "QB's own dive short of the line", false)

func test_qb_past_the_line_is_no_sack() -> void:
	var w := _world()
	_assert_sack(_tackle(w, _qb(w), Vector2(26, 28)), false, "QB scrambled past the line")

func test_qb_tackled_after_a_throw_is_no_sack() -> void:
	var w := _world()
	w.forward_pass_thrown = true   # he caught his own tipped pass
	_assert_sack(_tackle(w, _qb(w), Vector2(26, 21)), false, "QB tackled after a throw")

func test_other_carrier_behind_the_line_is_no_sack() -> void:
	var w := _world()
	var rb: Athlete = w.find_role(0, Athlete.Role.RB)
	w.ball.hold(rb.id)   # the handoff
	_assert_sack(_tackle(w, rb, Vector2(29, 21)), false, "RB tackled behind the line")

func test_qb_tackled_after_a_kick_is_no_sack() -> void:
	var w := _world()
	w.kicked = true   # his own blocked punt, picked back up
	_assert_sack(_tackle(w, _qb(w), Vector2(26, 21)), false, "QB tackled after his kick")

func test_the_flag_reaches_a_client() -> void:
	var w := _world()
	var d := _tackle(w, _qb(w), Vector2(26, 21))
	var host := RecordingHost.new()
	host.mode = NetSession.Mode.SERVER
	host.protocol_version = 5
	host.assign_fn = func(_peer): return 3
	host.release_fn = func(_peer): pass
	host._on_peer_connected(2)
	host._on_packet(2, var_to_bytes(P.hello(5)))   # seated on an athlete
	host.broadcast_event("tackle", d)
	var sent: Array = host.sent.filter(func(s): return s[1]["k"] == "ev")
	assert_eq(sent.size(), 1, "the host sends the tackle once")
	var client := NetSession.new()
	client.mode = NetSession.Mode.CLIENT
	var got := []
	client.event_received.connect(func(n, data): got.append([n, data]))
	if sent.size() == 1:
		client._on_packet(1, var_to_bytes(sent[0][1]))
	assert_eq(got.size(), 1, "the client gets it")
	if got.size() == 1:
		assert_eq([got[0][0], got[0][1].get("sack")], ["tackle", true], "a tackle with its sack flag")
		var hud := HudLine.new()
		hud.track("snap", {}, w)
		hud.track(got[0][0], got[0][1], w)
		assert_true(hud.line("TACKLE", w).begins_with("SACK  ·  -"), "the client's HUD line says SACK (%s)" % hud.line("TACKLE", w))
	host.free()
	client.free()
