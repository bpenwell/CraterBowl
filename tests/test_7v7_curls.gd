extends "res://tests/test_case.gd"
## #951: 7v7 Classic Curls against the built-in Cover 2 from 20 starting spots. The curl settles
## where the flat defender sits, so a throw at the usual read time is picked or broken up. Each level
## starts this read `curls_read` earlier and hits the receiver on his stem: Hard 1.25 s (#951), Normal
## 1.1 s and Easy 1.5 s (#988; Easy's read_delay takes 0.5 s back, and its misses keep it the worst).

const AI := preload("res://src/sim/ai.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const World := preload("res://src/sim/world.gd")

func test_hard_curls_beat_cover_2() -> void:
	var totals := _sample("hard")
	assert_eq(totals.throw, 20, "all twenty calls produce a throw")
	assert_true(totals.catch >= 12 and totals.interception <= 3,
		"Hard completes most curls without the picks: %s" % totals)
	print("    7v7 Hard Curls against Cover 2: %s" % totals)

## #988: at their usual read Normal threw 12 picks and no catch in the sample, Easy no catch.
func test_normal_and_easy_complete_curls() -> void:
	var hard := _sample("hard")
	var normal := _sample("normal")
	var easy := _sample("easy")
	print("    7v7 Curls against Cover 2: Normal %s, Easy %s" % [normal, easy])
	assert_true(normal.catch >= 6 and normal.interception <= 2, "Normal completes curls without the picks: %s" % normal)
	assert_true(easy.catch >= 4 and easy.interception <= 3, "Easy completes some curls: %s" % easy)
	assert_true(hard.catch > normal.catch and normal.catch > easy.catch, "Hard > Normal > Easy catches: %d, %d, %d" % [hard.catch, normal.catch, easy.catch])

func _sample(level: String) -> Dictionary:
	var totals := {"throw": 0, "catch": 0, "interception": 0}
	for i in range(1, 60, 3):
		var world := World.new()
		Roster.new().build(world, 7)
		var match_game := Match.new(world)
		match_game.start(0, 12.0 + i * 36.0 / 59.0)
		match_game.downs.down = 2
		world.call_defense("cover_2")
		var ai := AI.new()
		ai.set_difficulty(level)
		ai._calls = 3   # 2nd and 10 with this rotation point calls Curls (AI.choose_play)
		world.event.connect(func(kind, _data):
			if totals.has(kind):
				totals[kind] += 1)
		for tick in Tick.HZ * 20:
			ai.presnap_tick(world, [], Tick.DT, 2, match_game.downs.distance())
			world.step(ai.think(world, []), Tick.DT)
			if world.phase == World.Phase.DEAD:
				break
		assert_eq(world.play_name, "Curls", "the bot calls Curls at each spot")
		assert_eq(world.phase, World.Phase.DEAD, "the sample ran to the whistle")
	return totals
