extends "res://tests/test_case.gd"
## #91: spike and kneel (src/sim/clock_plays.gd), through the host's action path
## (Protocol.apply_action). Spike: down used, spot kept, clock stopped. Kneel: 1 yd lost,
## clock running between plays. Only the offense's QB, only pre-snap on a scrimmage down.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Clock := preload("res://src/sim/clock.gd")
const ClockPlays := preload("res://src/sim/clock_plays.gd")
const Protocol := preload("res://src/net/protocol.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Replay := preload("res://src/sim/replay.gd")
const DT := 1.0 / 60.0
const R := Athlete.Role

func _match(los: float = 40.0) -> Match:
	var w := World.new()
	var cx := w.field.width / 2.0
	var pairs := [[R.C, 0.0, R.DL, -1.5], [R.QB, 0.0, R.LB, 0.0], [R.WR, -18.0, R.CB, -18.0], [R.WR, 18.0, R.CB, 18.0], [R.RB, 4.0, R.S, -8.0], [R.OL, -2.5, R.DL, 1.5], [R.OL, 2.5, R.S, 8.0]]
	for t in 2:
		for p in pairs:
			w.add_two_way(t, p[0], cx + p[1], p[2], cx + p[3])
	var m := Match.new(w)
	m.start(0, los)
	return m

func _qb(m) -> Athlete:
	return m.world.find_role(m.world.offense_team, R.QB)

## Presnap seconds after the whistle and the next snap's line-up.
func _between_plays(m, seconds: float) -> void:
	for i in int(round(seconds / DT)):
		m.tick(DT)
		m.world.step({}, DT)

func test_spike_uses_the_down_and_stops_the_clock() -> void:
	var m := _match()
	var events := []
	m.world.event.connect(func(n, d): events.append([n, d]))
	assert_true(Protocol.apply_action(m, _qb(m).id, {"a": "spike"}), "the QB spikes")
	assert_eq(m.world.phase, World.Phase.DEAD, "the play is over at once")
	assert_eq(events.map(func(e): return e[0]), ["snap", "incomplete"], "a snap, then an incompletion")
	assert_eq(events[1][1].get("clock_play"), "spike", "tagged for the HUD")
	assert_near((events[1][1]["at"] as Vector2).y, 40.0, 0.001, "thrown down at the line")
	assert_near(m.clock.remaining, Clock.QUARTER_LENGTH, 0.001, "no time off the clock")
	var out := m.next_play()
	assert_eq([out["outcome"], m.downs.down, m.downs.los], ["next_down", 2, 40.0], "2nd down at the same spot")
	assert_true(not m.clock.running_between_plays, "clock stopped")
	_between_plays(m, 5.0)
	assert_near(m.clock.remaining, Clock.QUARTER_LENGTH, 0.001, "and it stays stopped before the next snap")

func test_kneel_loses_a_yard_and_keeps_the_clock_running() -> void:
	var m := _match()
	var qb := _qb(m)
	assert_true(Protocol.apply_action(m, qb.id, {"a": "kneel"}), "the QB kneels")
	assert_eq(m.world.phase, World.Phase.DEAD, "the play is over at once")
	assert_eq(m.world.ball.holder_id, qb.id, "the QB is down with it")
	assert_near(m.world.dead_ball_spot.y, 40.0 - ClockPlays.KNEEL_LOSS, 0.001, "1 yd behind the line")
	assert_true(m.clock.running_between_plays, "an in-bounds tackle short of the line: the clock runs")
	var out := m.next_play()
	assert_eq([out["outcome"], m.downs.down, m.downs.los], ["next_down", 2, 39.0], "2nd down, 1 yd back")
	_between_plays(m, 5.0)
	assert_near(m.clock.remaining, Clock.QUARTER_LENGTH - 5.0, 0.05, "the clock ran between plays")

func test_kneel_on_fourth_down_turns_it_over() -> void:
	var m := _match()
	m.downs.down = 4
	assert_true(Protocol.apply_action(m, _qb(m).id, {"a": "kneel"}))
	assert_true(not m.clock.running_between_plays, "a 4th-down stop is a change of possession: clock stops")
	assert_eq(m.next_play()["outcome"], "turnover_on_downs")

func test_only_the_offense_qb_presnap_on_a_scrimmage_down() -> void:
	var m := _match()
	var w := m.world
	assert_true(not Protocol.apply_action(m, w.find_role(1, R.LB).id, {"a": "spike"}), "not the defense")
	assert_true(not Protocol.apply_action(m, w.find_role(0, R.WR).id, {"a": "kneel"}), "not a receiver")
	assert_true(m.call_kick("punt"))
	assert_true(not Protocol.apply_action(m, _qb(m).id, {"a": "spike"}), "not on a punt call")
	assert_true(m.call_kick(""))
	w.snap()
	assert_true(not Protocol.apply_action(m, _qb(m).id, {"a": "kneel"}), "not in live play")
	assert_eq(w.phase, World.Phase.LIVE, "a refused kneel leaves the live play alone")
	var t := _match()
	t.state = Match.State.TRY
	assert_true(not Protocol.apply_action(t, _qb(t).id, {"a": "spike"}), "not on a try")
	var c := _match()
	c.world.set_ruleset("chaosball")
	assert_true(not Protocol.apply_action(c, _qb(c).id, {"a": "kneel"}), "not in Chaosball")
	assert_eq(Protocol.sanitize_action({"a": "spike", "x": 1}), {"a": "spike"}, "wire shape: the action name only")

func test_spike_from_the_huddle_lines_up_and_snaps() -> void:
	var m := _match()
	m.huddles = true
	m.next_play()   # no result: an incomplete 1st down lines up in the huddle
	assert_true(m.world.huddle != 0, "offense in the huddle")
	assert_true(Protocol.apply_action(m, _qb(m).id, {"a": "spike"}), "spike from the huddle")
	assert_eq([m.world.phase, m.next_play()["outcome"], m.downs.down], [World.Phase.DEAD, "next_down", 3])

func test_prompt_only_late_in_a_half() -> void:
	var m := _match()
	var qb := _qb(m)
	assert_eq(ClockPlays.prompt(m, qb), "", "no hint at 2:30 of Q1")
	m.clock.quarter = 2
	m.clock.remaining = 45.0
	assert_eq(ClockPlays.prompt(m, qb), "{spike} SPIKE  ·  {kneel} KNEEL", "the QB's hint in the last minute of the half")
	assert_eq(ClockPlays.prompt(m, m.world.find_role(1, R.LB)), "", "never for the defense")

func test_replay_calls_a_kneel_no_sack() -> void:
	var m := _match()
	m.world.call_play("Inside Zone")
	var r := Replay.new()
	r.attach(m.world)
	assert_true(Protocol.apply_action(m, _qb(m).id, {"a": "kneel"}))
	assert_eq(r.plays.size(), 1, "one play recorded")
	assert_true(not (r.plays[0]["tags"] as Array).has("SACK"), "a kneel isn't a sack (%s)" % r.plays[0]["label"])
