extends "res://tests/test_case.gd"
## Bot rushers juke in a grab (#839, src/sim/ai_line_jukes.gd; docs/design/line-play-v2.md Phase 5):
## the beat cadence, difficulty's share of committed beats, back-to-back jukes changing sides,
## hashed picks that repeat, a straight first contact, the stick AI.think writes for engaged bot
## rushers only, and a real rep where the bot's juke opens the leverage window a human blocker
## misses or mirrors.

const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const JukeAI := preload("res://src/sim/ai_line_jukes.gd")
const AI := preload("res://src/sim/ai.gd")
const BotDifficulty := preload("res://src/sim/bot_difficulty.gd")
const T := preload("res://src/sim/tuning.gd")

const S := LinePlay.Side
const BEATS := 6   # beats in an ANCHOR hold (1.8 s at 0.3 s), the first one square

func _rusher(id := 7, serial := 3, rep := 2) -> Athlete:   # rep 2: his second contact
	var a := Athlete.new(id, 1, Athlete.Role.DL)
	a.jam_serial = serial
	a.read_reps = rep
	return a

func _sides(a: Athlete, rate: int) -> Array:
	var out := []
	for beat in BEATS:
		out.append(JukeAI.beat_side(a, rate, beat))
	return out

func test_the_side_changes_only_on_a_beat() -> void:
	var a := _rusher()
	var last := -1
	var changes := []
	for tick in roundi(T.ANCHOR_HOLD * Tick.HZ):
		a.engage_t = tick * Tick.DT
		var s := JukeAI.side(a, 100)
		if s != last:
			changes.append(tick)
			last = s
	var every := roundi(T.AI_JUKE_EVERY * Tick.HZ)
	assert_eq(changes[0], 0, "the grab starts square")
	assert_eq(JukeAI.beat_side(a, 100, 0), S.MIDDLE, "beat 0 is square: he has just been grabbed")
	for i in range(1, changes.size()):
		assert_eq(changes[i], i * every, "change %d lands on beat %d (every AI_JUKE_EVERY)" % [i, i])
	assert_eq(changes.size(), BEATS, "at rate 100 every later beat is a juke: %s" % [changes])

func test_back_to_back_jukes_change_sides() -> void:
	var fresh := {S.LEFT: 0, S.RIGHT: 0}
	for rep in range(2, 202):
		var sides := _sides(_rusher(7, 3, rep), 55)
		for beat in range(1, BEATS):
			if sides[beat] != S.MIDDLE and sides[beat - 1] != S.MIDDLE:
				assert_true(sides[beat] != sides[beat - 1], "rep %d beat %d keeps changing sides: %s" % [rep, beat, sides])
			elif sides[beat] != S.MIDDLE:
				fresh[sides[beat]] += 1
	assert_true(fresh[S.LEFT] > 50 and fresh[S.RIGHT] > 50, "a juke after a square beat goes either way: %s" % [fresh])

func test_difficulty_sets_how_often_he_commits() -> void:
	var rates := []
	for level in BotDifficulty.LEVELS:
		var rate: int = BotDifficulty.profile(level)["juke_rate"]
		var jukes := 0
		var beats := 0
		for rep in range(2, 402):
			for beat in range(1, BEATS):
				beats += 1
				if JukeAI.beat_side(_rusher(7, 3, rep), rate, beat) != S.MIDDLE:
					jukes += 1
		var share := float(jukes) / beats
		assert_near(share, rate / 100.0, 0.05, "%s commits on about %d%% of beats" % [level, rate])
		rates.append(share)
	assert_true(rates[0] < rates[1] and rates[1] < rates[2], "Easy < Normal < Hard: %s" % [rates])
	assert_eq(_sides(_rusher(), 0), [S.MIDDLE, S.MIDDLE, S.MIDDLE, S.MIDDLE, S.MIDDLE, S.MIDDLE], "rate 0 never jukes")

func test_jukes_repeat_and_change_with_play_rep_and_athlete() -> void:
	var first := []
	for rep in range(2, 32):
		first.append(_sides(_rusher(7, 3, rep), 55))
	var again := []
	var next_play := []
	var other := []
	for rep in range(2, 32):
		again.append(_sides(_rusher(7, 3, rep), 55))
		next_play.append(_sides(_rusher(7, 4, rep), 55))
		other.append(_sides(_rusher(8, 3, rep), 55))
	assert_eq(again, first, "same play, athlete and rep: the same jukes")
	assert_true(next_play != first, "the next play draws again")
	assert_true(other != first, "another rusher draws his own")
	var kinds := {}
	for sides in first:
		kinds[str(sides)] = true
	assert_true(kinds.size() > 10, "30 reps give varied rhythms (%d)" % kinds.size())

func test_his_first_contact_is_straight() -> void:
	for serial in 50:
		assert_eq(_sides(_rusher(7, serial, 1), 100), [S.MIDDLE, S.MIDDLE, S.MIDDLE, S.MIDDLE, S.MIDDLE, S.MIDDLE],
			"play %d: his first contact of the match, no jukes even at rate 100" % serial)
	assert_true(_sides(_rusher(7, 0, 2), 100).has(S.LEFT), "his second contact jukes")

## A pass-pro grab: QB with the ball, a human blocker holding Grab, a bot DL rusher on his second
## contact of the match.
func _grab(level: String, rate := -1) -> Dictionary:
	var w := World.new()
	var qb := w.add_athlete(0, Athlete.Role.QB, Vector2(29, 20.0))
	var blocker := w.add_athlete(0, Athlete.Role.OL, Vector2(30, 24.6))
	var rusher := w.add_athlete(1, Athlete.Role.DL, Vector2(30, 25.5))
	w.setup_formation(25.0)
	qb.position = Vector2(29, 20.0)
	blocker.position = Vector2(30, 24.6)
	blocker.facing = Vector2.DOWN
	rusher.position = Vector2(30, 25.5)
	rusher.read_reps = 1   # an earlier contact this match: this grab is his second
	assert_true(w.snap(), "QB takes the snap")
	w.step({}, Tick.DT)
	assert_eq(rusher.engaged_with, blocker.id, "the blocker grabs the rusher")
	assert_eq(w.block_mode(), LinePlay.Mode.ANCHOR, "pass pro")
	var ai := AI.new()
	ai.set_difficulty(level)
	if rate >= 0:
		for t in 2:
			ai.profiles[t] = ai.profiles[t].merged({"juke_rate": rate}, true)
	return {"w": w, "ai": ai, "qb": qb, "b": blocker, "d": rusher}

## Play the grab out. The human blocker stands square, or (`mirror`) puts his stick on the side
## the bot's stick takes, the same tick. Returns the leverage after each tick and the ticks the
## rusher juked (his stick reached a side it wasn't on, as `LinePlay.struggle` counts one),
## while they stay engaged. Tick t steps the grab's (t + 2)th engaged tick.
func _play(g: Dictionary, mirror: bool) -> Dictionary:
	var w: World = g.w
	var b: Athlete = g.b
	var d: Athlete = g.d
	var trace := []
	var juked := []
	for tick in roundi(T.ANCHOR_HOLD * Tick.HZ):
		var inputs: Dictionary = g.ai.think(w, [g.qb.id, b.id])
		var axis: Vector2 = (d.position - b.position).normalized()
		var right := Vector2(axis.y, -axis.x)
		var across: float = inputs[d.id]["dir"].dot(right)
		var stick := right * signf(across) if mirror and absf(across) >= T.JUKE_MIN else Vector2.ZERO
		inputs[b.id] = {World.HUMAN: true, "block": true, "dir": stick}
		var was: int = d.juke_side
		w.step(inputs, Tick.DT)
		if d.engaged_with != b.id:
			break
		if was >= 0 and d.juke_side != S.MIDDLE and d.juke_side != was:
			juked.append(tick)
		trace.append(d.leverage)
	return {"trace": trace, "juked": juked}

## Loop tick of beat `beat`'s first engaged tick (see `_play`).
func _beat_tick(beat: int) -> int:
	return beat * roundi(T.AI_JUKE_EVERY * Tick.HZ) - 1

func test_a_bot_juke_reaches_the_leverage_bar() -> void:
	var g := _grab("normal")
	var first := -1
	for beat in range(1, BEATS):
		if JukeAI.beat_side(g.d, BotDifficulty.profile("normal")["juke_rate"], beat) != S.MIDDLE:
			first = beat
			break
	assert_true(first > 0, "this Normal rep has a juke")
	var miss := _play(g, false)
	var window := ceili(T.MIRROR_WINDOW / Tick.DT)
	var opens := _beat_tick(first)
	assert_eq(miss.juked.slice(0, 1), [opens], "his first juke lands on its beat")
	assert_true(miss.trace.size() > opens + window + 1, "the grab lasts past the first juke's window")
	assert_near(miss.trace[opens - 1], 0.0, 0.001, "square until the juke beat")
	assert_near(miss.trace[opens + window + 1], -T.JUKE_GAIN, 0.001,
		"the juke a square blocker lets through moves the bar the rusher's way")
	var made := _play(_grab("normal"), true)
	assert_near(made.trace[opens - 1], 0.0, 0.001, "square until the juke beat")
	assert_near(made.trace[opens], T.MIRROR_GAIN, 0.001, "a blocker on the juke's side wins the window")
	assert_eq(_play(_grab("normal"), true), made, "the same grab repeats every juke")

func test_jukes_land_on_the_cadence() -> void:
	var g := _grab("hard")
	var rate: int = BotDifficulty.profile("hard")["juke_rate"]
	var rep := _play(g, true)
	var planned := 0
	for beat in range(1, BEATS):
		if JukeAI.beat_side(g.d, rate, beat) != S.MIDDLE and _beat_tick(beat) < rep.trace.size():
			planned += 1
			assert_true(_beat_tick(beat) in rep.juked, "beat %d's juke lands on its tick: %s" % [beat, rep.juked])
	assert_true(planned >= 2, "a Hard rusher jukes more than once in a grab: %s" % [rep.juked])
	var off := _grab("hard")
	off.ai.jukes_enabled = false
	assert_eq(_play(_grab("hard", 0), true), _play(off, true), "rate 0: his rush is untouched, as with jukes off")

func test_only_engaged_bot_rushers_juke() -> void:
	var g := _grab("normal", 100)
	var w: World = g.w
	var b: Athlete = g.b
	var d: Athlete = g.d
	d.engage_t = T.AI_JUKE_EVERY   # beat 1: a juke at rate 100
	var right := Vector2((d.position - b.position).normalized().y, -(d.position - b.position).normalized().x)
	var on: Dictionary = g.ai.think(w, [g.qb.id])
	g.ai.jukes_enabled = false
	var off: Dictionary = g.ai.think(w, [g.qb.id])
	assert_true(absf(on[d.id]["dir"].dot(right)) >= T.JUKE_MIN, "the engaged bot rusher's stick goes to a side")
	assert_true(absf(off[d.id]["dir"].dot(right)) < T.JUKE_MIN, "jukes off (the blocking station): his natural rush")
	assert_eq(on[b.id], off[b.id], "the bot blocker keeps his own steering")
	g.ai.jukes_enabled = true
	assert_true(not g.ai.think(w, [g.qb.id, d.id]).has(d.id), "a human rusher keeps his own stick")
