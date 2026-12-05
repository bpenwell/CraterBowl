extends "res://tests/test_case.gd"
## 1v1 Catching (#23, src/sim/catch_duel.gd): the setup on the scaled field, the bot QB's
## contested throws, scoring for both catchers and the first-to-15 win.

const World := preload("res://src/sim/world.gd")
const Drills := preload("res://src/sim/drills.gd")
const Duel := preload("res://src/sim/catch_duel.gd")
const AI := preload("res://src/sim/ai.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const MatchConfig := preload("res://src/sim/match_config.gd")
const DT := 1.0 / 60.0

func _duel() -> Array:
	var w := World.new()
	MatchConfig.apply_field(w.field, 7)   # what main does for every drill before build()
	var d := Duel.new()
	d.build(w, "duel")
	w.event.connect(d.on_event)
	d.start_rep(w)
	return [w, d]

## Step the race like main does. `policy(world, duel)` drives your catcher. Stops when the
## rep resets (returns true) or after max_frames (false).
func _rep(w: World, d: Duel, ai: AI, policy: Callable, max_frames := 600) -> bool:
	for i in max_frames:
		if d.tick(w, DT):
			d.start_rep(w)
			return true
		var inputs := ai.think(w, [d.me])
		d.override_inputs(w, inputs)
		inputs[d.me] = policy.call(w, d)
		w.step(inputs, DT)
	return false

func _idle(_w, _d) -> Dictionary:
	return {"dir": Vector2.ZERO, "sprint": false, World.HUMAN: true}

## Runs to where the throw comes down as soon as it's in the air.
func _chase(w, d) -> Dictionary:
	if d.spot == Vector2.INF or w.phase != World.Phase.LIVE:
		return _idle(w, d)
	var to: Vector2 = d.spot - w.get_athlete(d.me).position
	return {"dir": to.normalized() if to.length() > 0.2 else Vector2.ZERO, "sprint": true, World.HUMAN: true}

func test_setup_on_the_scaled_field() -> void:
	assert_true(Drills.valid("duel") and Drills.is_training("duel"), "duel is a training kind")
	var r := _duel()
	var w: World = r[0]
	var d: Duel = r[1]
	assert_eq(w.field.width, MatchConfig.SIZES[3]["width"], "3v3 field width")
	assert_eq(w.field.length, MatchConfig.SIZES[3]["length"], "3v3 field length")
	assert_eq(w.athletes.size(), 3, "QB, you, the rival")
	assert_eq(w.get_athlete(d.me).team, 0, "you")
	assert_eq(w.get_athlete(d.rival).team, 1, "the rival is on the other team (dressed as the opponent)")
	assert_true(w.ball.is_held_by(d._qb) and w.phase == World.Phase.LIVE, "each rep starts live with the bot QB holding the ball")
	assert_eq(d.title(), "1V1 CATCHING")
	var me: Vector2 = w.get_athlete(d.me).position
	var rv: Vector2 = w.get_athlete(d.rival).position
	assert_near(me.x + rv.x, w.field.width, 0.001, "catchers start mirrored about the middle")
	assert_near(me.y, rv.y, 0.001, "on the same line")

func test_spots_are_mirrored_pairs() -> void:
	var sum := Vector2.ZERO
	for s in Duel.SPOTS:
		sum += s
		assert_true(s.x == 0.0 or Duel.SPOTS.has(Vector2(-s.x, s.y)), "spot %s has its mirror" % s)
	assert_near(sum.x, 0.0, 0.001, "over a cycle neither side gets the short end")

func test_scoring_and_first_to_15() -> void:
	var r := _duel()
	var w: World = r[0]
	var d: Duel = r[1]
	d.on_event("catch", {"by": d.me})
	assert_eq(d.score, [1, 0], "your catch scores for you")
	assert_true(d.rep_over, "a catch ends the rep")
	d.on_event("interception", {"by": d.rival})
	assert_eq(d.score, [1, 0], "nothing more counts once the rep is over")
	d.start_rep(w)
	d.on_event("interception", {"by": d.rival})   # the open-catch rule names a rival catch an interception
	assert_eq(d.score, [1, 1], "the rival's catch scores for him")
	d.start_rep(w)
	d.on_event("incomplete", {})
	assert_eq(d.score, [1, 1], "a ball nobody catches scores nothing")
	assert_eq(d.reps, 3, "three reps")
	for i in Duel.WIN - 2:
		d.start_rep(w)
		d.on_event("catch", {"by": d.me})
	assert_eq(d.score, [Duel.WIN - 1, 1], "one short")
	assert_eq(d.winner, -1, "no winner at %d" % (Duel.WIN - 1))
	d.start_rep(w)
	d.on_event("catch", {"by": d.me})
	assert_eq(d.score, [Duel.WIN, 1], "the 15th catch")
	assert_eq(d.winner, 0, "first to 15 wins")
	assert_eq(d.result(), ["YOU WIN", "15 – 1  ·  %s" % Drills.clock_text(d.session_t)], "result lines")
	d.start_rep(w)
	d.on_event("interception", {"by": d.rival})
	assert_eq(d.score, [Duel.WIN, 1], "the race is over: no more scoring")
	assert_true(not d.tick(w, 1.0), "no more reps after the win")

func test_rival_reaching_15_wins() -> void:
	var r := _duel()
	var w: World = r[0]
	var d: Duel = r[1]
	for i in Duel.WIN:
		d.start_rep(w)
		d.on_event("interception", {"by": d.rival})
	assert_eq(d.winner, 1, "the rival wins at 15")
	assert_eq(d.result()[0], "BOT WINS")

## The real sim: the QB throws THROW_AT into the rep; standing still you never get there,
## so the bot rival takes it, and a catch whistles the rep dead.
func test_bot_qb_throws_and_rival_catches() -> void:
	var r := _duel()
	var w: World = r[0]
	var d: Duel = r[1]
	var ai := AI.new()
	var seen := []
	w.event.connect(func(n, _x): seen.append(n))
	assert_true(_rep(w, d, ai, _idle), "the rep ends and resets")
	assert_true(seen.has("throw"), "the bot QB threw")
	assert_eq(d.score, [0, 1], "the rival beat an idle catcher to it")
	assert_true(seen.has("duel_catch") and seen.has("whistle"), "the catch whistled the rep dead")
	assert_true(w.phase == World.Phase.LIVE and w.ball.is_held_by(d._qb), "next rep: live, QB has the ball")

## A catcher who runs to the ball wins some contested throws, and the race ends at 15.
func test_full_race_to_15() -> void:
	var r := _duel()
	var w: World = r[0]
	var d: Duel = r[1]
	var ai := AI.new()
	for i in 60:
		if d.winner >= 0:
			break
		_rep(w, d, ai, _chase)
	assert_true(d.winner >= 0, "someone reached 15 (%s)" % str(d.score))
	assert_eq(maxi(d.score[0], d.score[1]), Duel.WIN, "the winner has exactly 15")
	assert_true(d.score[0] > 0 and d.score[1] > 0, "both catchers won contested balls (%s)" % str(d.score))
	assert_true(d.reps >= Duel.WIN and d.session_t > 0.0, "reps %d, race clock %.1f" % [d.reps, d.session_t])

## The open-catch rule: in a contest the nearer hands catch it. Under the normal offense vs
## defense rule the same contest would be a breakup (nobody scores), or need a clear margin to pick.
func test_nearest_hands_take_contested_ball() -> void:
	for rival_nearer in [false, true]:
		var r := _duel()
		var w: World = r[0]
		var d: Duel = r[1]
		while d.spot == Vector2.INF:
			d.tick(w, DT)
			w.step({}, DT)
		var qb: Vector2 = w.get_athlete(d._qb).position
		var side: Vector2 = (d.spot - qb).normalized().orthogonal()   # across the ball's path: same depth
		var near: Vector2 = d.spot + side * 0.3
		var far: Vector2 = d.spot - side * 0.6
		w.get_athlete(d.me).position = far if rival_nearer else near
		w.get_athlete(d.rival).position = near if rival_nearer else far
		var events := []
		w.event.connect(func(n, _x): events.append(n))
		for i in 200:
			if d.rep_over:
				break
			w.step({d.me: _idle(w, d), d.rival: {"dir": Vector2.ZERO, "sprint": false}}, DT)
		assert_true(not events.has("breakup"), "no breakup between the catchers (%s)" % str(events))
		assert_eq(d.score, [0, 1] if rival_nearer else [1, 0], "the nearer catcher took it (rival nearer: %s)" % rival_nearer)

## #698 online: the host's race, seen by the client (who has the rival) through the `duel` event.
func _online(side: int) -> Duel:
	var d: Duel = _duel()[1]
	d.you = side
	d.rival_name = "RIVAL"
	return d

func _send(host: Duel, client: Duel) -> void:
	client.apply_state(host.state().merged({"t": host.session_t}))

func test_online_both_sides_see_the_same_race() -> void:
	var host := _online(0)
	var client := _online(1)
	host.session_t = 4.5
	_send(host, client)
	assert_eq(client.label(), "YOU 0 – 0 RIVAL  FIRST TO 15  0:04.5", "client scorebug (%s)" % client.label())
	host.on_event("interception", {"by": host.rival})   # the client's catcher catches it
	_send(host, client)
	assert_eq(host.score, [0, 1], "the client's catch scores for the rival on the host")
	assert_eq(client.score, host.score, "the client holds the host's score")
	assert_true(client.rep_over, "and the rep is over there too")
	assert_true(host.label().begins_with("YOU 0 – 1 RIVAL"), "host: %s" % host.label())
	assert_true(client.label().begins_with("YOU 1 – 0 RIVAL"), "client, from its side: %s" % client.label())
	assert_eq(client.banners.back(), ["YOU CAUGHT IT", "1 – 0", "good"], "client's banner")
	assert_eq(host.banners.back(), ["RIVAL CAUGHT IT", "0 – 1", "miss"], "host's banner")
	host.score = [3, Duel.WIN - 1]
	host.start_rep(_duel()[0])
	_send(host, client)
	assert_true(not client.rep_over, "the host's next rep reached the client")
	host.on_event("interception", {"by": host.rival})
	_send(host, client)
	assert_eq([host.winner, client.winner], [1, 1], "first to 15 wins on both")
	assert_eq(host.result()[0], "RIVAL WINS")
	assert_eq(client.result()[0], "YOU WIN")
	assert_true(client.result()[1].begins_with("15 – 3"), "client's score line, its own catches first: %s" % client.result()[1])
	host.restart(_duel()[0])
	_send(host, client)
	assert_eq([client.score, client.winner], [[0, 0], -1], "the host's rematch clears the client's race")

## Offline nothing changes: you are side 0 and the rival is the BOT.
func test_offline_labels_unchanged() -> void:
	var d: Duel = _duel()[1]
	assert_eq([d.you, d.rival_name], [0, "BOT"])
	d.on_event("interception", {"by": d.rival})
	assert_eq(d.banners.back(), ["BOT CAUGHT IT", "0 – 1", "miss"])
	assert_true(d.label().begins_with("YOU 0 – 1 BOT"), d.label())

## Wire data: a malformed `duel` event changes nothing; out-of-range numbers are clamped.
func test_client_state_is_checked() -> void:
	var c := _online(1)
	for bad in [{}, {"s": "1-0"}, {"s": [1]}, {"s": [1.0, 0]}, {"s": [1, "0"]}]:
		c.apply_state(bad.merged({"w": 1}))
		assert_eq([c.score, c.winner], [[0, 0], -1], "dropped: %s" % str(bad))
	c.apply_state({"s": [99, -4], "w": 7, "t": INF, "o": "yes"})
	assert_eq([c.score, c.winner, c.session_t, c.rep_over], [[Duel.WIN, 0], 1, 0.0, false], "clamped")
