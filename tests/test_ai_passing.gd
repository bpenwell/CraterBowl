extends "res://tests/test_case.gd"
## #613: larger Classic Deep Shot reads an underneath defender and keeps deep chances.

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

func _match(size: int, spot: float) -> Match:
	var w := World.new()
	Roster.new().build(w, size)
	var match_game := Match.new(w)
	match_game.start(0, spot)
	return match_game
