extends "res://tests/test_case.gd"
## #613: larger Classic Deep Shot reads an underneath defender and keeps deep chances.
## #967: a rusher free at the catch never gets the bot QB a grounding flag.
## #899: the bot QB reads a human defender as reaching (#821); bot defenders keep the automatic radii.

const AI := preload("res://src/sim/ai.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")

func test_large_deep_shot_reads_away_from_an_underneath_defender() -> void:
	assert_near(_read_target(false).x, 20.0, 0.01, "the open deep route wins on depth and separation")
	assert_near(_read_target(true).x, 32.0, 0.01, "a clear outside lane beats the covered deep route")
	assert_near(_read_target(true, "cover_1").x, 20.0, 0.01, "Cover 1 keeps the normal read")

func _read_target(underneath: bool, coverage := "cover_2") -> Vector2:
	var match_game := _match(5, 30.0)
	var w := match_game.world
	w.call_play("Deep Shot")
	w.call_defense(coverage)
	var qb = w.find_role(0, w.Athlete.Role.QB)
	var receivers: Array = w.receivers_in_order()
	qb.position = Vector2(20.0, 27.0)
	receivers[0].position = Vector2(20.0, 53.0)
	receivers[1].position = Vector2(32.0, 39.0)
	w.start_live_with(qb.id)
	w.route_paths.clear()
	w.play_time = 2.8
	for athlete in w.athletes:
		if athlete.team == 1:
			athlete.position = Vector2(38.0, 5.0)
	if underneath:
		w.find_role(1, w.Athlete.Role.LB).position = Vector2(20.0, 30.4)
	var targets: Array[Vector2] = []
	w.event.connect(func(kind, data):
		if kind == "throw":
			targets.append(data.target))
	AI.new().think(w, [])
	assert_eq(targets.size(), 1, "the bot releases the pass")
	return targets[0] if not targets.is_empty() else Vector2.ZERO

func test_large_deep_shot_keeps_attempts_and_cuts_interceptions() -> void:
	for size in [5, 7]:
		var totals := {"throw": 0, "catch": 0, "interception": 0, "downfield": 0}
		for i in range(2, 60, 3):
			var spot := 12.0 + i * 36.0 / 59.0
			var match_game := _match(size, spot)
			var w := match_game.world
			match_game.downs.down = 3
			var ai := AI.new()
			w.event.connect(func(kind, data):
				if totals.has(kind):
					totals[kind] += 1
				if kind == "throw" and data.target.y >= spot + 10.0:
					totals.downfield += 1)
			for tick in 1200:
				ai.presnap_tick(w, [], Tick.DT, 3, match_game.downs.distance())
				w.step(ai.think(w, []), Tick.DT)
				if w.phase == World.Phase.DEAD:
					break
		assert_eq(totals.throw, 20, "%dv%d passes across the sampled spots" % [size, size])
		assert_true(totals.interception <= (1 if size == 5 else 3), "fewer picks in %dv%d: %s" % [size, size, totals])
		assert_true(totals.downfield >= (12 if size == 5 else 3), "still takes downfield shots in %dv%d: %s" % [size, size, totals])
		assert_true(totals.catch >= 15, "finds completions in %dv%d: %s" % [size, size, totals])
		print("    %dv%d Deep Shot: %s" % [size, size, totals])

## #967: a DL free 2 yd in front of the QB on the tick he catches the snap (blockers gone), every
## receiver still at the line. The QB used to throw the led route spot right then, 5+ yd from anyone:
## grounding. Now he holds (drifts) until a legal throw opens or he's sacked.
func test_free_rusher_at_the_catch_never_draws_grounding() -> void:
	for play in ["Mesh", "Curls", "Flood", "Deep Shot"]:
		var w := _match(7, 40.0).world
		w.call_play(play)
		w.call_defense("cover_1")
		assert_true(w.snap(), "snap")
		var ai := AI.new()
		for tick in 60:
			if not w.snap_in_flight():
				break
			w.step(ai.think(w, []), Tick.DT)
		var qb = w.find_role(0, w.Athlete.Role.QB)
		assert_true(w.ball.is_held_by(qb.id), "%s: the QB caught the snap" % play)
		for a in w.athletes:
			a.engaged_with = -1
			if a.team == 0 and a.role in [w.Athlete.Role.C, w.Athlete.Role.OL]:
				a.position = Vector2(1.0 + a.id, w.los_y - 15.0)   # nobody left to pick him up
		var dl = w.find_role(1, w.Athlete.Role.DL)
		dl.position = qb.position + Vector2(0.0, 2.0)
		dl.velocity = Vector2.ZERO
		for tick in 600:
			if w.phase != World.Phase.LIVE or w.forward_pass_thrown:
				break
			w.step(ai.think(w, []), Tick.DT)
		assert_true(w.flags.is_empty(), "%s: no grounding flag, got %s" % [play, w.flags])
		assert_true(w.forward_pass_thrown or w.phase != World.Phase.LIVE, "%s: a legal throw or a sack" % play)

## #899: a human defender may hold reach (#821), so the bot QB reads him CATCH_REACH_BONUS bigger.
## 3v3 Classic: the deep middle route is the best read, the short out the other one. A CB 1.2 yd off
## the deep route's early arc is outside a bot's pick reach (INT_RADIUS + CONTEST_MARGIN, 0.95 yd)
## and inside a reaching human's (1.45 yd).
func test_human_defender_off_the_arc_moves_the_read() -> void:
	var deep := Vector2(15.0, 15.0)
	var out := Vector2(24.0, 6.0)
	var cb := Vector2(16.2, 3.0)
	assert_near(_reach_read(deep, out, cb, false), deep.x, 0.01, "a bot CB 1.2 yd off the arc: today's deep read")
	assert_near(_reach_read(deep, out, cb, true), out.x, 0.01, "a human CB there can reach it: the QB throws the out")
	assert_near(_reach_read(deep, out, cb, true, false), deep.x, 0.01, "no human reach (practice): the deep read")

## #899: separation takes a human's reach off too. A lone receiver past the line with the CB 1.8 yd
## behind him is open against a bot (AI_QB_MIN_SEPARATION 1.5 yd) and covered against a human, so
## the unpressured QB, inside his max hold, waits.
func test_human_defender_tightens_separation() -> void:
	var wr := Vector2(15.0, 10.0)
	var behind := Vector2(24.0, -2.0)   # behind the line: not a read
	var cb := Vector2(15.0, 11.8)
	assert_near(_reach_read(wr, behind, cb, false), wr.x, 0.01, "a bot CB 1.8 yd off: he throws")
	assert_eq(_reach_read(wr, behind, cb, true), -1.0, "a human CB 1.8 yd off: he waits")

## x of the 3v3 bot QB's throw (-1 = he holds) with the WRs and one CB at these spots (y from the
## line), every other defender far behind the QB. `human`: the CB is human-controlled.
func _reach_read(wr0: Vector2, wr1: Vector2, cb_at: Vector2, human: bool, reach := true) -> float:
	var w := _match(3, 20.0).world
	w.call_play("Curls")
	w.call_defense("cover_2")
	var line := Vector2(0.0, w.los_y)
	var qb = w.find_role(0, w.Athlete.Role.QB)
	var wrs: Array = w.receivers_in_order()
	qb.position = Vector2(15.0, -3.0) + line
	wrs[0].position = wr0 + line
	wrs[1].position = wr1 + line
	w.start_live_with(qb.id)
	w.route_paths.clear()
	w.play_time = 2.8
	for a in w.athletes:
		if a.team == 1:
			a.position = Vector2(2.0, -15.0) + line
	var cb = w.find_role(1, w.Athlete.Role.CB)
	cb.position = cb_at + line
	var ai := AI.new()
	ai.reach_enabled = reach
	var x := [-1.0]
	w.event.connect(func(kind, data):
		if kind == "throw":
			x[0] = data.target.x)
	ai.think(w, [cb.id] if human else [])
	return x[0]

func _match(size: int, spot: float) -> Match:
	var w := World.new()
	Roster.new().build(w, size)
	var match_game := Match.new(w)
	match_game.start(0, spot)
	return match_game
