extends "res://tests/test_case.gd"
## #754: twenty distinct 5v5 Classic Slants snaps against the normal Cover 2 landmarks.

const AI := preload("res://src/sim/ai.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")

func test_normal_slants_finds_the_cover_2_window() -> void:
	var totals := _sample("normal", "cover_2", 2, 10.0, "Slants")
	assert_eq(totals.throw, 20, "all twenty calls produce a throw")
	assert_true(totals.catch >= 10, "at least half of the crossing passes complete: %s" % totals)
	assert_true(totals.interception <= 6, "at most half of the previous picks: %s" % totals)
	print("    5v5 Normal Slants against Cover 2: %s" % totals)

func test_hard_slants_finds_the_window_at_higher_pass_power() -> void:
	var totals := _sample("hard", "cover_2", 2, 10.0, "Slants")
	assert_eq(totals.throw, 20)
	assert_true(totals.catch >= 15 and totals.interception <= 4,
		"Hard completes most throws without more picks: %s" % totals)
	print("    5v5 Hard Slants against Cover 2: %s" % totals)

func test_easy_slants_keeps_its_delayed_cover_2_read() -> void:
	var totals := _sample("easy", "cover_2", 2, 10.0, "Slants")
	assert_eq(totals, {"throw": 20, "catch": 9, "interception": 8},
		"Easy preserves the existing sample")

func test_slants_keeps_its_cover_1_read() -> void:
	var totals := _sample("normal", "cover_1", 2, 10.0, "Slants")
	assert_eq(totals, {"throw": 20, "catch": 19, "interception": 0},
		"man coverage preserves the existing sample")

func test_mesh_keeps_its_cover_2_read() -> void:
	var totals := _sample("normal", "cover_2", 1, 10.0, "Mesh")
	assert_eq(totals, {"throw": 20, "catch": 20, "interception": 0},
		"Mesh preserves the existing sample")

func test_deep_shot_still_completes_against_cover_2() -> void:
	var totals := _sample("normal", "cover_2", 3, 16.0, "Deep Shot")
	assert_eq(totals.throw, 20, "all twenty Deep Shots get off")
	assert_true(totals.catch >= 16 and totals.interception <= 4,
		"Deep Shot retains at least its previous results: %s" % totals)

func _sample(level: String, coverage: String, down: int, distance: float, play: String) -> Dictionary:
	var totals := {"throw": 0, "catch": 0, "interception": 0}
	for i in range(down - 1, 60, 3):
		var world := World.new()
		Roster.new().build(world, 5)
		var match_game := Match.new(world)
		match_game.start(0, 12.0 + i * 36.0 / 59.0)
		match_game.downs.down = down
		world.call_defense(coverage)
		var ai := AI.new()
		ai.set_difficulty(level)
		world.event.connect(func(kind, _data):
			if totals.has(kind):
				totals[kind] += 1)
		for tick in Tick.HZ * 20:
			ai.presnap_tick(world, [], Tick.DT, down, distance)
			world.step(ai.think(world, []), Tick.DT)
			if world.phase == World.Phase.DEAD:
				break
		assert_eq(world.play_name, play, "the bot called the intended play")
		assert_eq(world.phase, World.Phase.DEAD, "the sample ran to the whistle")
	return totals
