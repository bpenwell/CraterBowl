extends "res://tests/test_case.gd"
## Bot linemen use their difficulty's mirror delay. A juke gets one deterministic roll,
## and a missed reaction gives the rusher the regular leverage gain. #938: they keep mirroring
## while a pass is in the air.

const Athlete := preload("res://src/sim/athlete.gd")
const AI := preload("res://src/sim/ai.gd")
const BotDifficulty := preload("res://src/sim/bot_difficulty.gd")
const T := preload("res://src/sim/tuning.gd")
const World := preload("res://src/sim/world.gd")
const LineAI := preload("res://src/sim/ai_line.gd")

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

## #938: the pass in the air. Every tick of its flight the engaged bot blocker keeps an input that
## holds his block and carries his mirror tag, so a bot rusher's juke after the throw is mirrored
## on the level's reaction tick (before, the blocker had no input and every such juke landed).
func test_mirrors_while_the_pass_is_in_the_air() -> void:
	for level in BotDifficulty.LEVELS:
		var reaction_tick := ceili(float(BotDifficulty.profile(level)["mirror_delay"]) / Tick.DT)
		var f := _flight(level)
		assert_true(f.tagged, "%s: the engaged blocker has an input with his mirror tag every tick of the flight" % level)
		assert_true(f.held, "%s: his input holds the block (stick on the rusher) every tick of the flight" % level)
		assert_true(f.opened >= 0, "%s: the bot rusher jukes after the throw" % level)
		assert_true(f.leverage.size() > f.opened + reaction_tick, "%s: the pass is still in the air on the reaction tick" % level)
		for index in reaction_tick:
			assert_near(f.leverage[f.opened + index], 0.0, 0.001, "%s keeps the juke pending before the reaction tick" % level)
		assert_near(f.leverage[f.opened + reaction_tick], T.MIRROR_GAIN, 0.001, "%s mirrors the juke on its reaction tick" % level)

## A bot OL holding a bot DL (his second contact: he jukes on every beat), the QB's deep pass
## thrown right after the grab, away from the line. Steps all-bot inputs until the ball comes down.
func _flight(level: String) -> Dictionary:
	var spot := 25.0
	var w := World.new()
	var qb := w.add_athlete(0, Athlete.Role.QB, Vector2(26, spot - 5.0))
	var blocker := w.add_athlete(0, Athlete.Role.OL, Vector2(30, spot - 0.4))
	var rusher := w.add_athlete(1, Athlete.Role.DL, Vector2(30, spot + 0.5))
	w.setup_formation(spot)
	qb.position = Vector2(26, spot - 5.0)
	blocker.position = Vector2(30, spot - 0.4)
	blocker.facing = Vector2.DOWN
	rusher.position = Vector2(30, spot + 0.5)
	rusher.read_reps = 1   # an earlier contact this match: this grab is his second, so he jukes (#839)
	assert_true(w.snap(), "QB takes the snap")
	w.step({}, Tick.DT)
	assert_eq(rusher.engaged_with, blocker.id, "the bot lineman grabs the rusher")
	assert_true(w.throw(qb.id, Vector2(8, spot + 30.0), 1.0), "the QB throws deep, away from the line")
	var ai := AI.new()
	ai.set_difficulty(level)
	for t in 2:
		ai.profiles[t] = ai.profiles[t].merged({"juke_rate": 100, "mirror_miss": 0}, true)
	var f := {"tagged": true, "held": true, "opened": -1, "leverage": []}
	while w.phase == World.Phase.LIVE and w.ball.state == w.ball.State.IN_FLIGHT and rusher.engaged_with == blocker.id:
		var inputs := ai.think(w, [])
		var bi: Dictionary = inputs.get(blocker.id, {})
		f.tagged = f.tagged and bi.has(LineAI.MIRROR_PROFILE)
		f.held = f.held and bi.get("dir", Vector2.ZERO).dot((rusher.position - blocker.position).normalized()) > 0.99
		w.step(inputs, Tick.DT)
		if f.opened < 0 and rusher.mirror_t > 0.0:
			f.opened = f.leverage.size()
		f.leverage.append(rusher.leverage)
	return f
