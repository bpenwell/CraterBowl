extends "res://tests/test_case.gd"
## #956: 3v3's throw clock (BallFlight.step_pass_clock). 3v3 has no linemen, so against a zone
## nobody rushes and an idle QB used to hold a live play, and the match, forever. A QB still
## holding the ball behind the line THROW_CLOCK s after the snap is sacked where he stands.
## 5v5 and 7v7 (a pass rush) have no clock; a throw or a run past the line stops it.

const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const AI := preload("res://src/sim/ai.gd")
const BallFlight := preload("res://src/sim/ball_flight.gd")
const T := preload("res://src/sim/tuning.gd")
const DT := Tick.DT

func _match(size: int, los: float = 15.0) -> Match:
	var w := World.new()
	Roster.new().build(w, size)
	var m := Match.new(w)
	m.start(0, los)
	return m

func _step(w: World, seconds: float) -> void:
	for i in int(round(seconds / DT)):
		if w.phase != World.Phase.LIVE:
			return
		w.step({}, DT)

func test_idle_3v3_qb_is_sacked_at_the_throw_clock() -> void:
	var m := _match(3)
	var w := m.world
	var events := []
	w.event.connect(func(n, d): events.append([n, d]))
	assert_true(w.snap(), "the 3v3 QB snaps it himself")
	var qb := w.find_role(0, Athlete.Role.QB)
	var at := qb.position
	_step(w, 1.0)
	assert_eq(BallFlight.pass_clock_left(w), -1.0, "the HUD hides it early in the down")
	_step(w, T.THROW_CLOCK - 1.1)
	assert_eq(w.phase, World.Phase.LIVE, "still live just before the clock")
	assert_near(BallFlight.pass_clock_left(w), 0.1, DT * 1.5, "the HUD counts it down")
	_step(w, 0.2)
	assert_eq(w.phase, World.Phase.DEAD, "the whistle at THROW_CLOCK")
	assert_near(w.hold_t, T.THROW_CLOCK, DT * 1.5, "after THROW_CLOCK s of holding it")
	var tackle: Array = events.filter(func(e): return e[0] == "tackle")
	assert_eq(tackle.size(), 1, "one tackle")
	if tackle.size() == 1:
		var d: Dictionary = tackle[0][1]
		assert_eq([d["by"], d["carrier"], d.get("throw_clock")], [-1, qb.id, true], "the QB, by nobody, tagged")
		assert_eq(d["spot"], at, "sacked where he stands")
	var out := m.next_play()
	assert_eq([out["outcome"], m.downs.down, m.downs.los], ["next_down", 2, at.y], "2nd down at the sack spot")

func test_5v5_and_7v7_have_no_throw_clock() -> void:
	for size in [5, 7]:
		var w := _match(size).world
		assert_true(w.snap(), "%dv%d snaps" % [size, size])
		_step(w, 0.5)   # the snap reaches the QB
		_step(w, T.THROW_CLOCK + 2.0)   # nobody moves, so nobody rushes
		assert_eq(w.phase, World.Phase.LIVE, "%dv%d: an idle QB is the rush's problem, not a clock's" % [size, size])
		assert_eq(BallFlight.pass_clock_left(w), -1.0, "%dv%d: no clock on the HUD" % [size, size])

func test_the_clock_stops_past_the_line_and_after_a_throw() -> void:
	var w := _match(3).world
	w.snap()
	var qb := w.find_role(0, Athlete.Role.QB)
	_step(w, 2.0)
	qb.position.y = w.los_y + 1.0   # scrambles past the line: a runner now
	_step(w, T.THROW_CLOCK)
	assert_eq(w.phase, World.Phase.LIVE, "a QB past the line runs on")
	assert_eq(BallFlight.pass_clock_left(w), -1.0, "and the HUD drops the clock")
	w = _match(3).world
	w.snap()
	qb = w.find_role(0, Athlete.Role.QB)
	_step(w, 2.0)
	assert_true(w.throw(qb.id, qb.position + Vector2(0, 20), 0.7, false, false), "throws at 2 s")
	assert_eq(BallFlight.pass_clock_left(w), -1.0, "no clock once the ball is out")
	var held := w.hold_t
	_step(w, 0.5)
	assert_near(w.hold_t, held, 0.0001, "and it stops counting")

## The issue's repro: an idle human QB (athlete 0), bots everywhere else, a 1-minute quarter.
## Before #956 the first offensive snap never ended.
func test_idle_3v3_match_reaches_final() -> void:
	var m := _match(3, 25.0)
	var w := m.world
	m.clock.quarter_length = 60.0
	m.clock.reset()
	var ai := AI.new()
	var humans := [0]
	var dead_t := 0.0
	var longest := 0.0
	for i in int(30.0 * 60.0 / DT):   # 30 min of match time: plenty for a 4-minute game
		if m.clock.final:
			break
		m.tick(DT)
		ai.presnap_tick(w, humans, DT, m.downs.down, m.downs.distance())
		w.step(ai.think(w, humans), DT)
		if w.phase == World.Phase.LIVE:
			longest = maxf(longest, w.play_time)
		if w.phase == World.Phase.DEAD:
			dead_t += DT
			if dead_t > 0.5:
				m.next_play()
				dead_t = 0.0
	assert_true(m.clock.final, "the idle 3v3 match reaches FINAL (longest play %.1f s)" % longest)
	assert_true(longest < 20.0, "no live play runs away (longest %.1f s)" % longest)
