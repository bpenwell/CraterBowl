extends "res://tests/test_case.gd"
## #152: the private Classic hurry-up preset (src/sim/hurry_up.gd). After an ordinary in-bounds dead
## ball the next down lines up HURRY_UP_NEXT_PLAY_DELAY after the whistle with a HURRY_UP_PLAY_CLOCK
## play clock. A score, timeout, one-minute warning, change of possession, out of bounds,
## incompletion, flag or period end keeps the normal timing. Off by default; the lobby setting is
## the host's, private Classic only, and rides the lobby state to clients.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Clock := preload("res://src/sim/clock.gd")
const Lobby := preload("res://src/net/lobby.gd")
const LobbyControls := preload("res://src/game/lobby_controls.gd")
const Penalties := preload("res://src/sim/penalties.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const T := preload("res://src/sim/tuning.gd")
const R := Athlete.Role
const DT := Tick.DT
const HURRY := [T.HURRY_UP_NEXT_PLAY_DELAY, T.HURRY_UP_PLAY_CLOCK]
const NORMAL := [T.NEXT_PLAY_DELAY, Clock.PLAY_CLOCK]

func _match(hurry := true, los := 25.0) -> Match:
	var w := World.new()
	var cx := w.field.width / 2.0
	var pairs := [[R.C, 0.0, R.DL, -1.5], [R.QB, 0.0, R.LB, 0.0], [R.WR, -18.0, R.CB, -18.0], [R.WR, 18.0, R.CB, 18.0], [R.RB, 4.0, R.S, -8.0], [R.OL, -2.5, R.DL, 1.5], [R.OL, 2.5, R.S, 8.0]]
	for t in 2:
		for p in pairs:
			w.add_two_way(t, p[0], cx + p[1], p[2], cx + p[3])
	var m := Match.new(w)
	m.start(0, los)
	m.hurry_up = hurry
	return m

## Snap, then end the down with world event `n` at offense yard `y` (the event Match listens to).
func _down(m: Match, n: String, y: float, data := {}) -> void:
	assert_true(m.world.snap(), "snapped")
	m.world.phase = World.Phase.DEAD
	var d := {"spot": Vector2(m.world.field.width / 2.0, y), "team": m.world.offense_team}
	d.merge(data, true)
	m.world.event.emit(n, d)

## [whistle-to-lineup delay, play clock the next down starts with].
func _timing(m: Match) -> Array:
	var delay := m.next_play_delay()
	m.next_play()
	return [delay, m.clock.play_clock]

func test_off_by_default_keeps_the_normal_timing() -> void:
	assert_true(not Match.new(World.new()).hurry_up and not Lobby.new().settings["hurry_up"], "off unless the host turns it on")
	var m := _match(false)
	_down(m, "tackle", 29.0)
	assert_eq(_timing(m), NORMAL, "default game")

func test_in_bounds_tackle_hurries_the_next_down() -> void:
	var m := _match()
	_down(m, "tackle", 29.0)
	assert_eq(_timing(m), HURRY, "in-bounds tackle")
	assert_eq(m.play_clock_shown(), 12, "the scorebug reads PLAY :12")
	assert_eq([m.downs.down, m.downs.distance()], [2, 6.0], "the next down is set: 2nd & 6")
	_down(m, "tackle", 40.0)
	assert_eq(_timing(m), HURRY, "a first down in bounds")
	assert_eq(m.downs.down, 1)

func test_hurried_clock_auto_snaps_at_zero() -> void:
	var m := _match()
	var snaps := []
	m.match_event.connect(func(n, _d): if n == "auto_snap": snaps.append(n))
	_down(m, "tackle", 29.0)
	m.next_play()
	for i in int(round((T.HURRY_UP_PLAY_CLOCK - 0.1) / DT)):
		m.tick(DT)
	assert_true(m.world.phase == World.Phase.PRESNAP and snaps.is_empty(), "still presnap at 0.1 s left")
	for i in int(round(0.2 / DT)):
		m.tick(DT)
	assert_true(m.world.phase == World.Phase.LIVE and snaps.size() == 1, "the 12 s clock runs out into the auto-snap")

func test_out_of_bounds_and_incompletions_keep_the_normal_timing() -> void:
	var m := _match()
	_down(m, "out_of_bounds", 29.0)
	assert_eq(_timing(m), NORMAL, "out of bounds")
	_down(m, "incomplete", m.downs.los, {"at": Vector2(20.0, 40.0)})
	assert_eq(_timing(m), NORMAL, "incomplete pass")

func test_scores_keep_the_normal_timing() -> void:
	var m := _match()
	_down(m, "touchdown", m.goal())
	assert_eq(_timing(m), NORMAL, "touchdown")
	assert_eq(m.state, Match.State.TRY)
	var s := _match(true, 2.0)
	_down(s, "tackle", -0.5)
	assert_eq(_timing(s), NORMAL, "safety")
	assert_eq(s.state, Match.State.KICKOFF)

func test_changes_of_possession_keep_the_normal_timing() -> void:
	var m := _match()
	assert_true(m.world.snap())
	m.world.event.emit("interception", {"by": 8, "team": 1})
	m.world.phase = World.Phase.DEAD
	m.world.event.emit("tackle", {"spot": Vector2(20.0, 40.0), "team": 1})
	assert_eq(_timing(m), NORMAL, "interception return")
	assert_eq(m.downs.offense_team, 1)
	var f := _match()
	assert_true(f.world.snap())
	f.world.event.emit("recovery", {"team": 1, "turnover": true})
	f.world.phase = World.Phase.DEAD
	f.world.event.emit("tackle", {"spot": Vector2(20.0, 30.0), "team": 1})
	assert_eq(_timing(f), NORMAL, "lost fumble")
	var d := _match()
	d.downs.down = 4
	_down(d, "tackle", 29.0)
	assert_eq(_timing(d), NORMAL, "turnover on downs")
	assert_eq(d.downs.offense_team, 1)

func test_timeouts_and_the_warning_keep_the_normal_timing() -> void:
	var m := _match()
	_down(m, "tackle", 29.0)
	assert_true(m.call_timeout(1), "a timeout at the dead ball")
	assert_eq(_timing(m), NORMAL, "timeout before the lineup")
	_down(m, "tackle", 31.0)
	m.next_play()
	assert_true(m.call_timeout(0) and m.clock.play_clock == Clock.PLAY_CLOCK, "a timeout on a hurried down restarts the full clock")
	var w := _match()
	w.clock.quarter = 2
	w.clock.remaining = Clock.WARNING_TIME + 0.5
	assert_true(w.world.snap())
	for i in int(round(1.0 / DT)):
		w.tick(DT)   # live: the warning comes due, the play finishes first
	w.world.phase = World.Phase.DEAD
	w.world.event.emit("tackle", {"spot": Vector2(20.0, 29.0), "team": 0})
	w.tick(DT)   # dead ball: the warning stops the clock
	assert_eq(_timing(w), NORMAL, "one-minute warning")

func test_flags_and_period_ends_keep_the_normal_timing() -> void:
	var m := _match()
	_down(m, "tackle", 29.0)
	m.world.flags = [Penalties.make("illegal_man_downfield", 0, true, 25.0, 10.0)]
	assert_eq(_timing(m), NORMAL, "accepted flag")
	var q := _match()
	q.clock.remaining = 0.0
	_down(q, "tackle", 29.0)
	assert_eq(_timing(q), NORMAL, "the quarter ends on the play")
	assert_eq(q.clock.quarter, 2)

func test_rules_that_never_hurry() -> void:
	var c := _match()
	c.world.set_ruleset("chaosball")
	_down(c, "tackle", 29.0)
	assert_eq(c.next_play_delay(), T.NEXT_PLAY_DELAY, "Chaosball")
	var short := _match()
	short.clock.play_clock_length = 4.0   # --playclock=4 (debug hosts)
	_down(short, "tackle", 29.0)
	assert_eq(_timing(short), [T.HURRY_UP_NEXT_PLAY_DELAY, 4.0], "a shorter debug clock stays shorter")

func test_lobby_setting_is_the_private_classic_hosts() -> void:
	var host := Lobby.new()
	host.add(1, "Host")
	host.add(2, "Guest")
	host.set_ready(2, true)
	assert_true(not host.set_setting(2, "hurry_up", true), "only the host")
	assert_true(not host.set_setting(1, "hurry_up", "yes"), "a bool")
	assert_true(LobbyControls.apply(host, 1, KEY_P) and host.settings["hurry_up"], "the host's P turns it on")
	assert_true(not host.players[2]["ready"], "a settings change un-readies the others")
	assert_true(host.summary().contains("Hurry-up on") and LobbyControls.hint(host).contains("[P] hurry-up"), host.summary())
	var client := Lobby.new()
	client.from_dict(host.to_dict())
	assert_true(client.settings["hurry_up"] and client.summary().contains("Hurry-up on"), "the client sees the host's preset")
	client.from_dict({"settings": {"hurry_up": 1}})
	assert_true(not client.settings["hurry_up"], "junk reads as off")
	client.from_dict({"settings": {"mercy": true}})
	assert_true(not client.settings["hurry_up"], "a host without the setting reads as off")
	var queue := Lobby.new()
	queue.expected = 2
	assert_true(not queue.set_setting(1, "hurry_up", true), "queue rules stay fixed")
	assert_true(not LobbyControls.hint(queue).contains("[P]"))
	for mode in ["chaosball", "duel"]:
		var other := Lobby.new()
		other.add(1, "Host")
		assert_true(other.set_setting(1, "mode", mode) and not other.set_setting(1, "hurry_up", true), "%s has no hurry-up" % mode)
		assert_true(not other.summary().contains("Hurry-up") and not LobbyControls.hint(other).contains("[P]"), other.summary())

func test_kickoff_applies_the_lobby_setting() -> void:
	var m := _match(false)
	var settings := Lobby.new().settings
	settings["hurry_up"] = true
	m.apply_lobby(settings, true)
	assert_true(m.hurry_up and not m.mercy_enabled, "the host's preset reaches the match")
	m.apply_lobby(settings, false)
	assert_true(not m.hurry_up, "a drill (1v1 Catching) never hurries")
	m.apply_lobby({"mercy": false, "quarter_minutes": 2.5}, true)
	assert_true(not m.hurry_up and m.clock.quarter_length == 150.0, "a lobby without the key is off")
