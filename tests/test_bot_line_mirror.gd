extends "res://tests/test_case.gd"
## Bot linemen use their difficulty's mirror delay. A juke gets one deterministic roll,
## and a missed reaction gives the rusher the regular leverage gain.

const Athlete := preload("res://src/sim/athlete.gd")
const AI := preload("res://src/sim/ai.gd")
const BotDifficulty := preload("res://src/sim/bot_difficulty.gd")
const T := preload("res://src/sim/tuning.gd")
const World := preload("res://src/sim/world.gd")

func test_mirrors_after_the_configured_delay() -> void:
	for level in BotDifficulty.LEVELS:
		var delay: float = BotDifficulty.profile(level)["mirror_delay"]
		var reaction_tick := ceili(delay / Tick.DT)
		var trace := _rep(level, 25.0, 0)
		for index in reaction_tick:
			assert_near(trace[index], 0.0, 0.001, "%s keeps the bar still before the reaction tick" % level)
		assert_near(trace[reaction_tick], T.MIRROR_GAIN, 0.001, "%s mirrors on its reaction tick" % level)
		assert_near(trace.back(), T.MIRROR_GAIN, 0.001, "%s settles one gain for the juke" % level)

func test_miss_settles_one_regular_juke_gain() -> void:
	var trace := _rep("normal", 25.0, 100)
	for index in ceili(float(BotDifficulty.profile("normal")["mirror_delay"]) / Tick.DT):
		assert_near(trace[index], 0.0, 0.001, "the juke remains pending before the reaction")
	assert_near(trace.back(), -T.JUKE_GAIN, 0.001, "a missed window helps the rusher once")

func test_real_profiles_repeat_and_can_miss() -> void:
	var mirrors := 0
	var misses := 0
	for spot in range(20, 36):
		var first := _rep("normal", float(spot))
		assert_eq(_rep("normal", float(spot)), first, "same juke at the same spot repeats")
		if first.back() > 0.0:
			mirrors += 1
		elif first.back() < 0.0:
			misses += 1
	assert_true(mirrors > 0 and misses > 0, "real Normal reactions include mirrors and misses (%d, %d)" % [mirrors, misses])

func _rep(level: String, spot: float, forced_miss := -1) -> Array[float]:
	var w := World.new()
	var qb := w.add_athlete(0, Athlete.Role.QB, Vector2(26, spot - 5.0))
	var blocker := w.add_athlete(0, Athlete.Role.OL, Vector2(30, spot - 0.4))
	var rusher := w.add_athlete(1, Athlete.Role.DL, Vector2(30, spot + 0.5))
	w.setup_formation(spot)
	qb.position = Vector2(26, spot - 5.0)
	blocker.position = Vector2(30, spot - 0.4)
	blocker.facing = Vector2.DOWN
	rusher.position = Vector2(30, spot + 0.5)
	assert_true(w.snap(), "QB takes the snap")
	w.step({}, Tick.DT)
	assert_eq(rusher.engaged_with, blocker.id, "the bot lineman grabs the rusher through World.step")
	var ai := AI.new()
	ai.set_difficulty(level)
	if forced_miss >= 0:
		ai.profiles[0] = ai.profiles[0].duplicate()
		ai.profiles[0]["mirror_miss"] = forced_miss
	var leverage: Array[float] = []
	for frame in ceili(T.MIRROR_WINDOW / Tick.DT) + 1:
		_juke_tick(w, ai, qb.id, rusher.id, Vector2.RIGHT)
		leverage.append(rusher.leverage)
	return leverage

func _juke_tick(w: World, ai: AI, qb: int, rusher: int, direction: Vector2) -> void:
	var inputs := ai.think(w, [qb, rusher])
	inputs[rusher] = {World.HUMAN: true, "dir": direction}
	w.step(inputs, Tick.DT)
