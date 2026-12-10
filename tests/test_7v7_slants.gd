extends "res://tests/test_case.gd"
## #755: 7v7 Classic Slants against Cover 3, with Cover 2 as a control.

const AI := preload("res://src/sim/ai.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")

func test_cover_3_slants_avoid_the_underneath_defender() -> void:
	var totals := _sample("cover_3", "normal")
	assert_eq(totals.throw, 20, "all twenty calls produce a throw")
	assert_true(totals.catch >= 6, "the QB finds completion windows: %s" % totals)
	assert_true(totals.interception <= 8, "the QB halves the previous picks: %s" % totals)
	print("    7v7 Normal Slants against Cover 3: %s" % totals)

func test_hard_cover_3_slants_avoid_the_underneath_defender() -> void:
	var totals := _sample("cover_3", "hard")
	assert_eq(totals.throw, 20)
	assert_true(totals.catch >= 6 and totals.interception <= 4,
		"Hard also finds catches with fewer picks: %s" % totals)
	print("    7v7 Hard Slants against Cover 3: %s" % totals)

func test_cover_2_slants_keep_their_existing_results() -> void:
	assert_eq(_sample("cover_2", "normal"), {"throw": 20, "catch": 9, "interception": 0})

func test_easy_cover_3_slants_keep_their_existing_results() -> void:
	assert_eq(_sample("cover_3", "easy"), {"throw": 20, "catch": 12, "interception": 4})

func _sample(coverage: String, level: String) -> Dictionary:
	var totals := {"throw": 0, "catch": 0, "interception": 0}
	for i in range(1, 60, 3):
		var world := World.new()
		Roster.new().build(world, 7)
		var match_game := Match.new(world)
		match_game.start(0, 12.0 + i * 36.0 / 59.0)
		match_game.downs.down = 2
		world.call_defense(coverage)
		var ai := AI.new()
		ai.set_difficulty(level)
		world.event.connect(func(kind, _data):
			if totals.has(kind):
				totals[kind] += 1)
		for tick in Tick.HZ * 20:
			ai.presnap_tick(world, [], Tick.DT, 2, match_game.downs.distance())
			world.step(ai.think(world, []), Tick.DT)
			if world.phase == World.Phase.DEAD:
				break
		assert_eq(world.play_name, "Slants", "the bot calls Slants at each spot")
		assert_eq(world.phase, World.Phase.DEAD, "the sample ran to the whistle")
	return totals
