extends "res://tests/test_case.gd"
## #614, #761: 3v3 Mesh and Slants find throwing windows against zone and man.

const AI := preload("res://src/sim/ai.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")

func test_3v3_cover_2_crossing_reads_keep_passes_and_cut_picks() -> void:
	for down in [1, 2]:
		var expected_play := "Mesh" if down == 1 else "Slants"
		var totals := _probe(down, expected_play, "normal")
		assert_eq(totals.throw, 20, "%s keeps all 20 attempts" % expected_play)
		assert_true(totals.catch >= (16 if down == 1 else 8), "%s finds completions: %s" % [expected_play, totals])
		assert_true(totals.interception <= 2, "%s avoids the congested window: %s" % [expected_play, totals])
		print("    3v3 Cover 2 %s: %s" % [expected_play, totals])

func test_3v3_easy_slants_keeps_its_completions() -> void:
	var totals := _probe(2, "Slants", "easy")
	assert_eq(totals.throw, 20, "Easy Slants keeps all 20 attempts")
	assert_true(totals.catch >= 15, "Easy keeps its existing delayed read: %s" % totals)

func test_3v3_cover_1_crossing_reads_find_completions() -> void:
	for down in [1, 2]:
		var play := "Mesh" if down == 1 else "Slants"
		var totals := _probe(down, play, "normal", "cover_1")
		assert_eq(totals.throw, 20, "%s keeps all 20 attempts" % play)
		assert_true(totals.catch >= 8, "%s finds man-coverage completions: %s" % [play, totals])
		assert_true(totals.interception <= 4, "%s avoids forced passes: %s" % [play, totals])
		print("    3v3 Cover 1 %s: %s" % [play, totals])

func _probe(down: int, expected_play: String, difficulty: String, coverage := "cover_2") -> Dictionary:
	var totals := {"throw": 0, "catch": 0, "interception": 0}
	for i in range(down - 1, 60, 3):
		var w := World.new()
		Roster.new().build(w, 3)
		var match_game := Match.new(w)
		match_game.start(0, 12.0 + i * 36.0 / 59.0)
		match_game.downs.down = down
		w.call_defense(coverage)
		var ai := AI.new()
		ai.set_difficulty(difficulty)
		w.event.connect(func(kind, _data):
			if totals.has(kind):
				totals[kind] += 1)
		for tick in 1200:
			ai.presnap_tick(w, [], Tick.DT, down, match_game.downs.distance())
			w.step(ai.think(w, []), Tick.DT)
			if w.phase == World.Phase.DEAD:
				break
		assert_eq(w.play_name, expected_play, "the bot calls the sampled crossing play")
	return totals
