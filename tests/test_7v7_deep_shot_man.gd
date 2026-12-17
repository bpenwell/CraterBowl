extends "res://tests/test_case.gd"
## #756: 7v7 Classic Deep Shot keeps its depth and completes passes against Cover 1.
## #772: against Hard man coverage the trailing defender sits under the ball's descent. A forced
## throw checks the whole arc and finds a clear receiver instead of throwing 20 straight picks.
## The ceiling is 2 of 20 (Normal v Normal throws none here); the base threw 20 for both QBs.
## #785: a deep safety sitting on the post's landing spot broke up every Easy v Easy and Normal v Hard
## throw (0 of 20). The floors are half of what the fix completes (10 and 20), and the base completed 0.

const AI := preload("res://src/sim/ai.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")

func test_cover_1_deep_shot_reaches_the_downfield_receiver() -> void:
	var totals := _sample("cover_1", 3, "Deep Shot")
	assert_eq(totals.throw, 20, "all twenty calls still attempt a pass")
	assert_true(totals.deep_target >= 18, "the QB still takes downfield shots: %s" % totals)
	assert_true(totals.deep_catch >= 8, "passes reach receivers at least ten yards downfield: %s" % totals)
	assert_true(totals.interception <= 2, "the early read avoids turnovers: %s" % totals)
	print("    7v7 Normal Deep Shot against Cover 1: %s" % totals)

func test_hard_cover_1_deep_shot_avoids_the_trailing_defender() -> void:
	var totals := _sample("cover_1", 3, "Deep Shot", "hard", "hard")
	assert_eq(totals.throw, 20, "all twenty calls still attempt a pass")
	assert_true(totals.interception <= 2, "Hard QB stops throwing into the trailing man defender: %s" % totals)
	assert_true(totals.catch >= 10, "Hard QB completes some throws against Hard Cover 1: %s" % totals)
	print("    7v7 Hard v Hard Deep Shot against Cover 1: %s" % totals)

func test_normal_qb_against_hard_cover_1_avoids_the_trailing_defender() -> void:
	var totals := _sample("cover_1", 3, "Deep Shot", "normal", "hard")
	assert_eq(totals.throw, 20, "all twenty calls still attempt a pass")
	assert_true(totals.interception <= 2, "Normal QB stops throwing into the Hard trailing defender: %s" % totals)
	assert_true(totals.catch >= 10, "Normal QB completes against Hard Cover 1 instead of the safety's breakup: %s" % totals)
	print("    7v7 Normal v Hard Deep Shot against Cover 1: %s" % totals)

func test_easy_cover_1_deep_shot_avoids_the_deep_safety() -> void:
	var totals := _sample("cover_1", 3, "Deep Shot", "easy", "easy")
	assert_eq(totals.throw, 20, "all twenty calls still attempt a pass")
	assert_true(totals.interception <= 2, "Easy QB avoids turnovers: %s" % totals)
	assert_true(totals.catch >= 5, "Easy QB completes against Easy Cover 1 instead of the safety's breakup: %s" % totals)
	print("    7v7 Easy v Easy Deep Shot against Cover 1: %s" % totals)

func test_cover_1_mesh_keeps_its_completions() -> void:
	var totals := _sample("cover_1", 1, "Mesh")
	assert_eq(totals.throw, 20)
	assert_eq(totals.catch, 20)
	assert_eq(totals.interception, 0)

func _sample(coverage: String, down: int, play: String, offense := "normal", defense := "normal") -> Dictionary:
	var totals := {"throw": 0, "catch": 0, "interception": 0, "deep_target": 0, "deep_catch": 0}
	for i in range(down - 1, 60, 3):
		var world := World.new()
		Roster.new().build(world, 7)
		var match_game := Match.new(world)
		var spot := 12.0 + i * 36.0 / 59.0
		match_game.start(0, spot)
		match_game.downs.down = down
		world.call_defense(coverage)
		var ai := AI.new()
		ai.set_difficulty(offense, 0)
		ai.set_difficulty(defense, 1)
		world.event.connect(func(kind, data):
			if totals.has(kind):
				totals[kind] += 1
			if kind == "throw" and data.target.y >= spot + 10.0:
				totals.deep_target += 1
			if kind == "catch" and data.at.y >= spot + 10.0:
				totals.deep_catch += 1)
		for tick in Tick.HZ * 20:
			ai.presnap_tick(world, [], Tick.DT, down, match_game.downs.distance())
			world.step(ai.think(world, []), Tick.DT)
			if world.phase == World.Phase.DEAD:
				break
		assert_eq(world.play_name, play, "the bot calls the sampled play at each spot")
		assert_eq(world.phase, World.Phase.DEAD, "the sample ran to the whistle")
	return totals
