extends "res://tests/test_case.gd"
## #823: bots hold the #821 reach on contested Classic passes, through the same input and rules.
## The comparisons play one pass twice, bot reach on and off, with the bots' steering zeroed so
## only the reach decision differs. The all-bot game shows reach firing in real play (the
## determinism test replays those games bit for bit).

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Ball := preload("res://src/sim/ball.gd")
const AI := preload("res://src/sim/ai.gd")
const T := preload("res://src/sim/tuning.gd")

## A released pass hanging at catch height at (ball_x, 35); a bot WR at x 20 and a bot CB at `cb_x`
## facing the throw (or with his back to it).
func _pass(ball_x: float, cb_x: float, cb_faces_throw := true) -> World:
	var w := World.new()
	var qb := w.add_athlete(0, Athlete.Role.QB, Vector2(20, 15))
	w.add_athlete(0, Athlete.Role.WR, Vector2(20, 35))
	if cb_x > 0.0:
		w.add_athlete(1, Athlete.Role.CB, Vector2(cb_x, 35)).facing = Vector2(0, -1 if cb_faces_throw else 1)
	w.start_live_with(qb.id)
	assert_true(w.throw(qb.id, Vector2(20, 35), 0.8), "release a real forward pass")
	w.ball.position = Vector3(ball_x, 35, T.CATCH_HEIGHT)
	w.ball.velocity = Vector3(0, 1, 0)
	return w

## Play the pass out with bot inputs, steering zeroed. Returns catch / breakup / interception / incomplete.
func _play(w: World, reach: bool, humans := [0]) -> String:
	var ai := AI.new()
	ai.reach_enabled = reach
	var result := ["incomplete"]
	w.event.connect(func(kind, _d):
		if kind in ["catch", "interception", "breakup"]:
			result[0] = kind)
	for i in 60:
		if w.ball.state != Ball.State.IN_FLIGHT:
			break
		var inputs := ai.think(w, humans)
		for id in inputs:
			inputs[id]["dir"] = Vector2.ZERO
		w.step(inputs, Tick.DT)
	return result[0]

func _reaches(inputs: Dictionary, id: int) -> bool:
	return inputs.get(id, {}).get("reach", false)

func test_contested_pass_draws_both_bots_reach() -> void:
	var w := _pass(21.5, 23.5)
	var inputs := AI.new().think(w, [0])
	assert_true(_reaches(inputs, 1), "the WR 1.5 yd off the ball reaches")
	assert_true(_reaches(inputs, 2), "the CB 2.0 yd off reaches (contest margin)")
	w.step(inputs, Tick.DT)
	assert_true(w.athletes[1].reaching or w.ball.is_held_by(1), "World takes the bot's hold like a human's")

func test_bots_reach_only_when_their_normal_hands_fall_short() -> void:
	var inputs := AI.new().think(_pass(20.8, 22.3), [0])
	assert_true(not _reaches(inputs, 1), "a WR 0.8 yd off catches it anyway: he keeps full speed")
	assert_true(_reaches(inputs, 2), "the CB 1.5 yd off needs his reach to contest")

func test_uncontested_or_unseen_passes_draw_no_reach() -> void:
	assert_true(not _reaches(AI.new().think(_pass(21.5, 0.0), [0]), 1), "nobody to beat: the WR keeps full speed")
	var inputs := AI.new().think(_pass(21.5, 24.0), [0])
	assert_true(not _reaches(inputs, 1) and not _reaches(inputs, 2), "a CB 2.5 yd off can't touch it: no contest")
	inputs = AI.new().think(_pass(22.0, 23.5), [0])
	assert_true(not _reaches(inputs, 1) and not _reaches(inputs, 2), "2.0 yd is past the WR's reaching hand: no contest")
	inputs = AI.new().think(_pass(21.5, 23.5, false), [0])
	assert_true(not _reaches(inputs, 1) and not _reaches(inputs, 2), "a CB with his back to the throw plays the hands")

func test_reaching_bot_receiver_turns_an_incomplete_into_a_catch() -> void:
	assert_eq(_play(_pass(21.5, 23.5), false), "incomplete", "1.5 yd: out of the automatic catch radius")
	assert_eq(_play(_pass(21.5, 23.5), true), "catch", "the reaching WR catches; the CB is too far to contest")
	assert_eq(_play(_pass(21.5, 23.5), true), "catch", "same play, same answer")

func test_reaching_bot_defender_answers_the_receivers_reach() -> void:
	assert_eq(_play(_pass(21.5, 23.2), false), "incomplete", "nobody within automatic reach")
	assert_eq(_play(_pass(21.5, 23.2), true, [0, 2]), "catch", "the WR reaches, a human CB 1.7 yd off doesn't")
	assert_eq(_play(_pass(21.5, 23.2), true), "breakup", "the bot CB's reach puts him in the contest")

func test_no_bot_reach_when_switched_off_in_chaos_or_for_humans() -> void:
	var w := _pass(21.5, 23.5)
	var ai := AI.new()
	ai.reach_enabled = false
	assert_true(not _reaches(ai.think(w, [0]), 1), "main turns bot reach off where humans can't reach")
	assert_true(not AI.new().think(w, [0, 1]).has(1), "a human receiver's input stays his own")
	w.set_ruleset("chaosball")
	var inputs := AI.new().think(w, [0])
	assert_true(not _reaches(inputs, 1) and not _reaches(inputs, 2), "no reach in Chaosball")

func test_all_bot_game_reaches_on_contested_balls() -> void:
	var w := World.new()
	Roster.new().build(w, 7)
	var m := Match.new(w)
	m.start(0, 25.0)
	var ai := AI.new()
	var reach_ticks := 0
	var dead_t := 0.0
	for i in int(4.0 * 60 * Tick.RATE):
		m.tick(Tick.DT)
		ai.presnap_tick(w, [], Tick.DT, m.downs.down, m.downs.distance())
		w.step(ai.think(w, []), Tick.DT)
		for a in w.athletes:
			if a.reaching:
				reach_ticks += 1
				assert_true(a.id != w.last_thrower_id and w.is_eligible_receiver(a), "only eligible athletes reach")
		if w.phase == World.Phase.DEAD:
			dead_t += Tick.DT
			if dead_t > 0.5:
				m.next_play()
				dead_t = 0.0
	assert_true(reach_ticks > 0, "bots reached in a 4-minute all-bot game (%d athlete-ticks)" % reach_ticks)
