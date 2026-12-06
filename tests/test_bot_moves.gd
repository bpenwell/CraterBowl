extends "res://tests/test_case.gd"
## #208: bots use the moves humans have (src/sim/ai_moves.gd). A bot carrier answers a dive with
## a spin or a dash (the hashed response for that dive), paid with a move charge, and slips the
## tackle; a human carrier gets no bot moves. Over a set of open-field dives, moves gain yards
## over the same runs with empty move meters. A bot team trailing in the last minute of a half
## calls a timeout when the clock runs after a play in bounds, and only then. All-bot sim runs show
## both in a real game.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const AI := preload("res://src/sim/ai.gd")
const Moves := preload("res://src/sim/ai_moves.gd")
const T := preload("res://src/sim/tuning.gd")
const DT := 1.0 / 60.0
const R := Athlete.Role

func _match(los: float = 25.0) -> Match:
	var w := World.new()
	Roster.new().build(w)
	var m := Match.new(w)
	m.start(0, los)
	return m

## A live play with a bot WR carrying at (x, 40) upfield and a CB `ahead` yd in front, `dx` across;
## everyone else far away. Returns [world, wr, cb].
func _open_field(dx: float, ahead: float, x := 26.0, wait := 0) -> Array:
	var w := _match().world
	w.snap()
	for i in 30 + wait: w.step({}, DT)
	var wr := w.find_role(0, R.WR)
	var cb := w.find_role(1, R.CB)
	for a in w.athletes:
		if a != wr and a != cb:
			a.position = Vector2(1.0 + a.id * 0.2, 2.0 if a.team == 0 else 98.0)
	wr.position = Vector2(x, 40.0)
	wr.velocity = Vector2(0, T.RUN_SPEED)
	wr.facing = Vector2(0, 1)
	cb.position = wr.position + Vector2(dx, ahead)
	cb.velocity = Vector2.ZERO
	w.ball.hold(wr.id)
	return [w, wr, cb]

## The CB dives straight at the carrier (what Steer.pursue does).
func _dive(w, wr, cb) -> void:
	cb.facing = (wr.position - cb.position).normalized()
	assert_true(w.tackle(cb.id), "the CB dives")

func test_carrier_answers_a_dive_with_the_hashed_move() -> void:
	var seen := {}
	for delay in 24:   # the dive's tick picks the answer: walk it through every response
		var s := _open_field(0.4, 2.0)
		var w = s[0]
		var wr = s[1]
		var cb = s[2]
		var ai := AI.new()
		ai.defense_enabled = false   # the CB dives on cue, not on his own
		for i in delay: w.step({}, DT)
		wr.position = Vector2(26, 40)
		cb.position = wr.position + Vector2(0.4, 2.0)
		_dive(w, wr, cb)
		var want := Moves.response(wr.id, cb.id, Moves.dive_tick(w, cb))
		seen[want] = true
		var ev := []   # (a lambda can't assign a captured local)
		w.event.connect(func(n, _d): ev.append(n))
		w.step(ai.think(w, []), DT)
		var label := "dive %d (%s)" % [delay, want if want != "" else "none"]
		match want:
			"spin":
				assert_true(wr.is_spinning(), label + ": spins")
				assert_near(wr.move_charge, 1.0, 0.05, label + ": the spin costs a charge")
			"dash":
				assert_true(wr.move_t > 0.0 and not wr.spin_move, label + ": dashes")
				assert_near(wr.move_charge, 1.0, 0.05, label + ": the dash costs a charge")
				assert_true(absf(wr.facing.x) > 0.9, label + ": square off the dive's line (%s)" % wr.facing)
			_:
				assert_eq(wr.move_t, 0.0, label + ": no move")
		for i in 40:
			w.step(ai.think(w, []), DT)
		if want != "":
			assert_true(not ev.has("tackle"), label + ": the move slips the dive")
	assert_eq(seen.size(), 3, "spin, dash and no move all came up %s" % [seen.keys()])

func test_spin_turns_away_from_the_diver() -> void:
	for dx in [-0.6, 0.6]:
		var s := _open_field(dx, 2.0)
		var w = s[0]
		var wr = s[1]
		var cb = s[2]
		_dive(w, wr, cb)
		var tick := Moves.dive_tick(w, cb)
		for i in 200:   # find a diver id/tick pair that spins (ids are fixed: shift the tick)
			if Moves.response(wr.id, cb.id, tick) == "spin":
				break
			w.play_time += DT
			tick = Moves.dive_tick(w, cb)
		assert_true(Moves.carrier(w, wr), "dx %.1f: he moves" % dx)
		assert_true(wr.is_spinning(), "dx %.1f: a spin" % dx)
		assert_true(signf(wr.facing.x) == -signf(dx), "dx %.1f: spins away from the diver (facing %s)" % [dx, wr.facing])

func test_dash_stays_on_the_field() -> void:
	var s := _open_field(-0.5, 2.0, 1.5)   # by the left sideline, diver coming from the field side
	var w = s[0]
	var wr = s[1]
	var cb = s[2]
	cb.position = wr.position + Vector2(-0.5, 2.0)   # he drifts outside the dive: away would be out
	_dive(w, wr, cb)
	for i in 200:
		if Moves.response(wr.id, cb.id, Moves.dive_tick(w, cb)) == "dash":
			break
		w.play_time += DT
	assert_true(Moves.carrier(w, wr), "he dashes")
	assert_true(wr.facing.x > 0.5, "toward the field, not out of bounds (facing %s)" % wr.facing)

func test_no_bot_moves_for_a_human_carrier_or_an_empty_meter() -> void:
	var s := _open_field(0.4, 2.0)
	var w = s[0]
	var wr = s[1]
	var cb = s[2]
	var ai := AI.new()
	ai.defense_enabled = false
	_dive(w, wr, cb)
	for i in 200:
		if Moves.response(wr.id, cb.id, Moves.dive_tick(w, cb)) != "":
			break
		w.play_time += DT
	ai.think(w, [wr.id])
	assert_eq(wr.move_t, 0.0, "a human carrier: no bot move")
	assert_near(wr.move_charge, 2.0, 0.001, "and no charge spent")
	wr.move_charge = 0.5
	ai.think(w, [])
	assert_eq(wr.move_t, 0.0, "a bot carrier with less than a charge can't move either")
	wr.move_charge = 2.0
	ai.think(w, [])
	assert_true(wr.move_t > 0.0, "with a charge the bot moves")

func test_no_move_for_a_dive_out_of_reach_or_away() -> void:
	var s := _open_field(0.0, Moves.REACT_RANGE + 0.5)
	var w = s[0]
	var wr = s[1]
	var cb = s[2]
	_dive(w, wr, cb)
	assert_true(not Moves.carrier(w, wr), "a dive from beyond REACT_RANGE draws nothing yet")
	cb.position = wr.position + Vector2(0, 1.5)
	cb.facing = Vector2(0, 1)
	assert_true(not Moves.carrier(w, wr), "a dive away from him draws nothing")

## Sixteen open-field pursuits of a bot carrier, from every side: with moves he gains more ground
## and is tackled less than the same runs with empty meters (the pre-#208 carrier).
func test_moves_gain_yards_over_the_old_carrier() -> void:
	var with_moves := _dive_runs(true)
	var without := _dive_runs(false)
	print("    moves: %.1f yd, %d tackles, %d moves; without: %.1f yd, %d tackles" % [with_moves[0], with_moves[1], with_moves[2], without[0], without[1]])
	assert_true(with_moves[2] >= 3, "carriers moved (%d)" % with_moves[2])
	assert_eq(without[2], 0, "empty meters: no moves")
	assert_true(with_moves[0] > without[0] + 5.0, "more yards with moves (%.1f vs %.1f)" % [with_moves[0], without[0]])
	assert_true(with_moves[1] < without[1], "fewer tackles with moves (%d vs %d)" % [with_moves[1], without[1]])

## [total yards, tackles, moves] over the pursuit set, each run 1.5 s. The CB starts 3 yd off the
## carrier at 45-degree steps; the snap-to-pursuit delay varies so the dives land on different ticks.
func _dive_runs(moves: bool) -> Array:
	var yards := 0.0
	var tackles := 0
	var count := 0
	for k in 16:
		var at := Vector2.from_angle(TAU * float(k % 8) / 8.0) * (2.5 if k < 8 else 3.5)
		var s := _open_field(at.x, at.y, 26.0, k * 3)
		var w = s[0]
		var wr = s[1]
		var ai := AI.new()
		var y0: float = wr.position.y
		for i in 90:
			if not moves:
				wr.move_charge = 0.0
			var before: float = wr.move_t
			w.step(ai.think(w, []), DT)
			if wr.move_t > before:
				count += 1
			if w.phase != World.Phase.LIVE:
				tackles += 1
				break
		yards += wr.position.y - y0
	return [yards, tackles, count]

## An all-bot game: bot carriers spin and dash, and every move is a carrier's.
func test_bot_game_carriers_spin_and_dash() -> void:
	var m := _match()
	var w := m.world
	var ai := AI.new()
	var spins := 0
	var dashes := 0
	var plays := 0
	var dead_t := 0.0
	var prev := {}
	for i in int(240.0 / DT):
		m.tick(DT)
		ai.presnap_tick(w, [], DT, m.downs.down, m.downs.distance())
		var c = w.carrier()
		w.step(ai.think(w, []), DT)
		for a in w.athletes:
			if a.move_t > prev.get(a.id, 0.0):
				assert_true(a == c, "only the carrier moves (athlete %d)" % a.id)
				if a.spin_move:
					spins += 1
				else:
					dashes += 1
			prev[a.id] = a.move_t
		if w.phase == World.Phase.DEAD:
			dead_t += DT
			if dead_t > 0.5:
				m.next_play()
				plays += 1
				dead_t = 0.0
				if m.is_final():
					break
	print("    bot game: %d plays, %d spins, %d dashes" % [plays, spins, dashes])
	assert_true(spins >= 1, "a bot carrier spins (%d in %d plays)" % [spins, plays])
	assert_true(dashes >= 1, "a bot carrier dashes (%d in %d plays)" % [dashes, plays])

# ---- timeouts ----

## Q4 with `left` s, team 0 down by `down`, the clock running after a tackle in bounds, presnap.
func _late(left: float, down: int, quarter := 4) -> Match:
	var m := _match()
	m.clock.quarter = quarter
	m.clock.remaining = left
	m.score = [0, down] if down >= 0 else [-down, 0]
	m.clock.running_between_plays = true
	return m

func test_trailing_bot_team_calls_a_late_timeout() -> void:
	var m := _late(45.0, 7)
	var called := []
	m.match_event.connect(func(n, d): if n == "timeout": called.append(d["team"]))
	assert_true(Moves.timeout(m, []), "trailing by 7 with 0:45 left: timeout")
	assert_eq(called, [0], "the trailing team (offense) called it")
	assert_eq(m.clock.timeouts[0], m.clock.timeout_limit - 1, "spent one")
	assert_true(not m.clock.running_between_plays, "the clock stops")
	assert_true(not Moves.timeout(m, []), "no second timeout while it's stopped")
	var d := _late(30.0, -3)   # team 1 trails and is on defense: it stops the offense's clock
	assert_true(Moves.timeout(d, []) and d.clock.timeouts[1] == d.clock.timeout_limit - 1, "a trailing defense calls it too")
	var h := _late(40.0, 7, 2)
	assert_true(Moves.timeout(h, []), "late in the first half as well")

func test_no_bot_timeout_outside_the_situation() -> void:
	assert_true(not Moves.timeout(_late(45.0, 0), []), "tied: none")
	assert_true(not Moves.timeout(_late(61.0, 7), []), "before the last minute: none")
	assert_true(not Moves.timeout(_late(45.0, 7, 3), []), "Q3, a quarter still to go in the half: none")
	var stopped := _late(45.0, 7)
	stopped.clock.running_between_plays = false
	assert_true(not Moves.timeout(stopped, []), "the clock already stopped: none")
	var human := _late(45.0, 7)
	var qb := human.world.find_role(0, R.QB)
	assert_true(not Moves.timeout(human, [qb.id]), "a human on the trailing team calls his own")
	assert_eq(human.clock.timeouts[0], human.clock.timeout_limit, "none spent for him")
	var out := _late(45.0, 7)
	out.clock.timeouts[0] = 0
	assert_true(not Moves.timeout(out, []), "no timeouts left: none")
	var live := _late(45.0, 7)
	live.world.snap()
	assert_true(not Moves.timeout(live, []) and live.clock.timeouts[0] == live.clock.timeout_limit, "never during a live play")

func test_leading_bot_team_never_calls_one() -> void:
	var m := _late(45.0, 7)
	m.score = [14, 7]   # bot team 0 leads: the clock running is what it wants
	var cb := m.world.find_role(1, R.CB)
	assert_true(not Moves.timeout(m, [cb.id]), "the leader lets it run (the trailing team is human)")
	assert_eq(m.clock.timeouts, [m.clock.timeout_limit, m.clock.timeout_limit], "nobody spent one")

## An all-bot game from Q4 0:55, team 0 down 7: the trailing team stops the clock, the leader never does.
func test_bot_game_trailing_team_calls_late_timeouts() -> void:
	var m := _match()
	var w := m.world
	m.clock.quarter = 4
	m.clock.remaining = 55.0
	m.score = [0, 7]
	var ai := AI.new()
	var called := []
	var trailing := true
	var dead_t := 0.0
	for i in int(240.0 / DT):
		m.tick(DT)
		var before: Array = m.clock.timeouts.duplicate()
		var score: Array = m.score.duplicate()
		if Moves.timeout(m, []):
			var t := 0 if m.clock.timeouts[0] < before[0] else 1
			called.append(t)
			trailing = trailing and score[t] < score[1 - t]
		ai.presnap_tick(w, [], DT, m.downs.down, m.downs.distance())
		w.step(ai.think(w, []), DT)
		if w.phase == World.Phase.DEAD:
			dead_t += DT
			if dead_t > 0.5:
				m.next_play()
				dead_t = 0.0
		if m.is_final():
			break
	print("    late game: timeouts by %s, score %s, final %s" % [called, m.score, m.is_final()])
	assert_true(called.has(0), "the trailing bot team called a timeout")
	assert_true(trailing, "every timeout came from the team behind at the time")
	assert_true(called.count(0) <= m.clock.timeout_limit, "never more than it has")
