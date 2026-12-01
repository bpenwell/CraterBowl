extends "res://tests/test_case.gd"
## #16: sudden-death overtime. A game tied after Q4 plays one OT period (quarter 5, label
## "OT m:ss") that opens with a kickoff to the team that kicked the opening kickoff. The first
## score of any kind ends the game (no try after an OT touchdown); an OT with no score ends tied.
## Covers 3v3, 5v5 and 7v7, Classic and Chaosball, no OT when not tied, and the snapshot.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Clock := preload("res://src/sim/clock.gd")
const Roster := preload("res://src/sim/roster.gd")
const Protocol := preload("res://src/net/protocol.gd")
const DT := 1.0 / 60.0

var mevents: Array = []

func _match(size: int, chaos: bool = false) -> Match:
	mevents.clear()
	var w := World.new()
	Roster.new().build(w, size)
	if chaos:
		w.set_ruleset("chaosball")
	var m := Match.new(w)
	m.start(0)
	m.match_event.connect(func(n, _d): mevents.append(n))
	return m

## Run Q4 out on an incompletion with the given score.
func _end_regulation(m, score: Array) -> Dictionary:
	m.score = score.duplicate()
	m.clock.quarter = 4
	m.clock.remaining = 0.0
	m.world.kicked = false
	m.world.phase = World.Phase.DEAD
	m.last_result = {"type": "incomplete"}
	return m.next_play()

## Resolve the pending OT kickoff as a touchback (Classic only).
func _touchback(m) -> void:
	assert_eq(m.state, m.State.KICKOFF)
	m.world.kicked = true
	m.world.phase = World.Phase.DEAD
	m.last_result = {"type": "touchback", "spot": m.goal() + 5.0, "team": m.world.offense_team}
	m.next_play()
	assert_eq(m.state, m.State.SCRIMMAGE)

func _play(m, result: Dictionary, kicked := false) -> Dictionary:
	m.world.kicked = kicked
	m.world.phase = World.Phase.DEAD
	m.last_result = result
	return m.next_play()

func test_tie_goes_to_overtime_at_every_size_and_mode() -> void:
	for chaos in [false, true]:
		for size in [3, 5, 7]:
			var tag := "%dv%d %s" % [size, size, "chaos" if chaos else "classic"]
			var m := _match(size, chaos)
			m.opening_receiver = 0
			m.clock.timeouts = [0, 0]
			var out := _end_regulation(m, [14, 14])
			assert_eq(out["outcome"], "overtime", tag)
			assert_true(out.get("switch_ends", false), tag + ": switch ends for OT")
			assert_true(not m.is_final(), tag + ": not final")
			assert_true(m.clock.overtime(), tag)
			assert_eq(m.clock.quarter, Clock.OVERTIME_QUARTER, tag)
			assert_eq(m.clock.label(), "OT 2:30", tag + ": OT label, a full quarter")
			assert_eq(m.clock.timeouts, [m.clock.timeout_limit, m.clock.timeout_limit], tag + ": fresh timeouts")
			assert_eq(mevents.count("overtime"), 1, tag + ": overtime event")
			if chaos:
				assert_eq(m.state, m.State.SCRIMMAGE, tag + ": no kicks in Chaosball")
				assert_eq(m.downs.offense_team, 1, tag + ": opening kicker gets the OT ball")
				assert_near(m.downs.los, m.kickoff_los(), 0.001, tag + ": at its own 25")
			else:
				assert_eq(m.state, m.State.KICKOFF, tag + ": OT opens with a kickoff")
				assert_eq(out["receiving"], 1, tag + ": opening kicker receives in OT")
				assert_eq(m.world.offense_team, 0, tag + ": opening receiver kicks")

func test_no_overtime_when_not_tied() -> void:
	for size in [3, 5, 7]:
		for chaos in [false, true]:
			var m := _match(size, chaos)
			var out := _end_regulation(m, [7, 3])
			assert_eq(out["outcome"], "final")
			assert_eq(out["winner"], 0)
			assert_true(m.is_final())
			assert_true(not m.clock.overtime(), "no OT")
			assert_eq(m.clock.label(), "FINAL")
			assert_true(not out.has("overtime"))
			assert_eq(mevents.count("overtime"), 0)

func test_overtime_touchdown_wins_without_a_try() -> void:
	for size in [3, 5, 7]:
		var m := _match(size)
		_end_regulation(m, [10, 10])
		_touchback(m)
		var off: int = m.downs.offense_team
		var out := _play(m, {"type": "touchdown", "team": off, "points": 6})
		assert_eq(out["outcome"], "final", "%dv%d: sudden death" % [size, size])
		assert_true(out.get("overtime", false))
		assert_eq(out["winner"], off)
		assert_eq(m.score[off], 16, "6 points, no try")
		assert_true(m.is_final())
		assert_eq(m.state, m.State.SCRIMMAGE, "no try pending")
		assert_eq(m.world.phase, World.Phase.DEAD)
		assert_eq(m.clock.label(), "FINAL/OT")
		assert_eq(mevents.count("final"), 1)

func test_overtime_field_goal_wins() -> void:
	var m := _match(7)
	_end_regulation(m, [3, 3])
	_touchback(m)
	var off: int = m.downs.offense_team
	var out := _play(m, {"type": "field_goal", "good": true, "team": off}, true)
	assert_eq(out["outcome"], "final")
	assert_eq(out["winner"], off)
	assert_eq(m.score[off], 6)

func test_overtime_safety_wins_for_the_defense() -> void:
	var m := _match(5)
	_end_regulation(m, [0, 0])
	_touchback(m)
	var off: int = m.downs.offense_team
	var out := _play(m, {"type": "tackle", "spot": -1.0, "team": off})
	assert_eq(out["outcome"], "final")
	assert_eq(out["winner"], 1 - off, "safety: the defense wins")

func test_overtime_defensive_touchdown_wins() -> void:
	var m := _match(7)
	_end_regulation(m, [7, 7])
	_touchback(m)
	var off: int = m.downs.offense_team
	var out := _play(m, {"type": "touchdown", "team": 1 - off, "points": 6})
	assert_eq(out["winner"], 1 - off)
	assert_true(m.is_final())

func test_non_scoring_plays_continue_overtime() -> void:
	var m := _match(7)
	_end_regulation(m, [0, 0])
	_touchback(m)
	var off: int = m.downs.offense_team
	var out := _play(m, {"type": "tackle", "spot": m.downs.los + 4.0, "team": off})
	assert_true(not m.is_final(), "a gain doesn't end OT")
	assert_eq(out["outcome"], "next_down")
	assert_true(m.clock.overtime())

func test_chaosball_overtime_first_touchdown_wins() -> void:
	for size in [3, 5, 7]:
		var m := _match(size, true)
		_end_regulation(m, [6, 6])
		var off: int = m.downs.offense_team
		# A turnover keeps OT going; the next touchdown ends it.
		var out := _play(m, {"type": "tackle", "spot": m.downs.los + 3.0, "team": off})
		assert_eq(out["outcome"], "turnover")
		assert_true(not m.is_final())
		out = _play(m, {"type": "touchdown", "team": 1 - off, "points": 6})
		assert_eq(out["outcome"], "final", "%dv%d chaos sudden death" % [size, size])
		assert_eq(out["winner"], 1 - off)
		assert_eq(m.clock.label(), "FINAL/OT")

func test_scoreless_overtime_ends_tied() -> void:
	for chaos in [false, true]:
		var m := _match(5, chaos)
		_end_regulation(m, [21, 21])
		m.clock.remaining = 0.0
		var out := _play(m, {"type": "incomplete"})
		assert_eq(out["outcome"], "final", "OT expires")
		assert_eq(out["winner"], -1, "the tie stands")
		assert_true(out.get("overtime", false))
		assert_eq(m.clock.quarter, Clock.OVERTIME_QUARTER, "no second overtime")
		assert_eq(m.clock.label(), "FINAL/OT")

func test_overtime_expires_between_plays_on_the_running_clock() -> void:
	var m := _match(7)
	_end_regulation(m, [0, 0])
	_touchback(m)
	m.clock.remaining = 0.5
	m.clock.running_between_plays = true
	for i in 120:
		m.tick(DT)
	assert_true(m.is_final(), "running clock ends OT between snaps")
	assert_eq(m.winner(), -1)

func test_overtime_clock_has_no_warning_or_extra_quarter() -> void:
	var c := Clock.new()
	c.start_overtime()
	assert_true(not c.advance_midhalf_quarter(), "OT is the last period")
	assert_near(c.half_remaining(), c.remaining, 0.001, "OT's end is the end of the game")
	c.remaining = 61.0
	for i in 200:
		c.tick(DT, true, false)
	assert_true(not c.take_warning(), "no one-minute warning in OT")
	assert_true(c.label().begins_with("OT 0:"), "OT clock label (%s)" % c.label())

func test_snapshot_carries_overtime_to_clients() -> void:
	var m := _match(3)
	_end_regulation(m, [7, 7])
	var copy := _match(3)
	Protocol.apply_snapshot(copy, Protocol.encode_snapshot(m, 10))
	assert_true(copy.clock.overtime(), "client sees OT from the existing quarter field")
	assert_eq(copy.clock.label(), "OT 2:30")
	_touchback(m)
	_play(m, {"type": "touchdown", "team": m.downs.offense_team, "points": 6})
	Protocol.apply_snapshot(copy, Protocol.encode_snapshot(m, 20))
	assert_eq(copy.clock.label(), "FINAL/OT")
