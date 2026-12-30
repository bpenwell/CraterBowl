extends "res://tests/test_case.gd"
## #914: bot rushers block a few punts and field goals (src/sim/ai_kick_rush.gd). Before, none did:
## they stood through the snap's flight and were still engaged at the line, 7-10 yd from the
## kicker, when the bot kicked. Cases: the hashed share of kicks a bot defense goes for the block
## (deterministic, ordered Easy < Normal < Hard); the dive (inside AI_KICK_DIVE_RANGE of the kick
## spot only) and the dash out of a block; rushers moving from the snap and the bot kick timing;
## and the issue's 4th-down sweep: a block call beats the bots' protection, and Normal blocks a
## few percent of kicks, only on its calls.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const AI := preload("res://src/sim/ai.gd")
const KickRush := preload("res://src/sim/ai_kick_rush.gd")
const BotDifficulty := preload("res://src/sim/bot_difficulty.gd")
const T := preload("res://src/sim/tuning.gd")
const DT := Tick.DT
const R := Athlete.Role

## A 7v7 match with team 0 lined up to kick (`kind` "punt" / "fg") on 4th down at `los`.
func _kick_match(kind: String, los: float) -> Match:
	var w := World.new()
	Roster.new().build(w)
	var m := Match.new(w)
	m.start(0, los)
	m.downs.down = 4
	m._setup_formation()
	assert_true(m.call_kick(kind), "%s called" % kind)
	return m

## Snap and step with no inputs until the kicker holds the ball; everyone but him and one DL parked.
func _kicker_with_ball(kind: String) -> Array:
	var w := _kick_match(kind, 30.0).world
	assert_true(w.snap(), "snapped")
	var k := w.kicker()
	for i in 60:
		if w.ball.is_held_by(k.id):
			break
		w.step({}, DT)
	var dl := w.find_role(1, R.DL)
	for a in w.athletes:
		if a != k and a != dl:
			a.position = Vector2(1.0 + a.id * 0.5, w.field.length * 0.5)
	return [w, k, dl]

func test_share_of_kicks_is_hashed_and_scaled_by_difficulty() -> void:
	var w := _kick_match("punt", 30.0).world
	var k := w.kicker()
	var counts := {}
	for level in BotDifficulty.LEVELS:
		var chance: float = BotDifficulty.profile(level)["kick_block"]
		var n := 0
		for i in 4000:
			w.los_y = 10.0 + float(i % 80)
			k.jam_serial = i / 80
			if KickRush.goes(w, k, chance):
				n += 1
				assert_true(KickRush.goes(w, k, chance), "the same play always gets the same answer")
		counts[level] = n
		assert_true(absf(n - chance * 4000.0) <= chance * 4000.0 * 0.3, "%s: about %.0f %% of kicks (%d of 4000)" % [level, chance * 100.0, n])
	assert_true(counts["easy"] < counts["normal"] and counts["normal"] < counts["hard"], "Easy < Normal < Hard %s" % [counts])
	assert_true(not KickRush.goes(w, k, 0.0), "a zero share never goes")

func test_dives_at_the_kick_in_range_never_out_of_range() -> void:
	for kind in ["punt", "fg"]:
		var r := _kicker_with_ball(kind)
		var w: World = r[0]
		var dl: Athlete = r[2]
		var spot: Vector2 = KickRush.spot(r[1])
		dl.position = spot + Vector2(0.5, T.AI_KICK_DIVE_RANGE + 1.5)
		var inp: Dictionary = KickRush.rush(w, dl, r[1])
		assert_true(not dl.is_diving(), "%s: out of range he runs, no dive" % kind)
		assert_true(inp["sprint"] and inp["dir"].dot((spot - dl.position).normalized()) > 0.99, "%s: sprinting at the kick spot" % kind)
		dl.position = spot + Vector2(0.5, T.AI_KICK_DIVE_RANGE - 0.5)
		KickRush.rush(w, dl, r[1])
		assert_true(dl.is_diving(), "%s: in range he dives" % kind)
		assert_true(dl.facing.dot((spot - dl.position).normalized()) > 0.99, "%s: dives at the kick spot" % kind)

func test_dashes_out_of_a_block() -> void:
	var r := _kicker_with_ball("fg")
	var w: World = r[0]
	var dl: Athlete = r[2]
	var c := w.find_role(0, R.C)
	c.position = dl.position + Vector2(0, -0.9)
	dl.engaged_with = c.id
	c.engaged_with = dl.id
	var charges := dl.move_charge
	KickRush.rush(w, dl, r[1])
	assert_true(dl.engaged_with < 0 and dl.move_t > 0.0 and not dl.spin_move, "dashes free of the block")
	assert_eq(dl.move_charge, charges - 1.0, "it costs a move charge, as a human's dash does")
	assert_true(dl.immune_t > 0.0, "the shed's immunity: the C can't take him again at once")

## Rushers used to get no input while the snap was in the air; the bot kicks after AI_KICK_HOLD.
func test_rushers_go_at_the_snap_and_the_kick_waits_for_the_hold() -> void:
	for kind in ["punt", "fg"]:
		var w := _kick_match(kind, 40.0).world
		var ai := AI.new()
		var kicked_at := -1.0
		var dl := w.find_role(1, R.DL)
		var start := dl.position
		assert_true(w.snap(), "snapped")
		var moved := false
		for i in 120:
			var inp := ai.think(w, [])   # a bot kick happens in here (Kick.protect)
			if w.kicked:
				kicked_at = w.play_time
				break
			if w.ball.state == w.ball.State.IN_FLIGHT:
				moved = moved or inp.has(dl.id)
			w.step(inp, DT)
		assert_true(moved and dl.position.distance_to(start) > 0.5, "%s: the DL rushes while the snap is in the air" % kind)
		assert_near(kicked_at, T.SNAP_TIME + T.AI_KICK_HOLD[kind], DT * 1.5, "%s: the bot kicks after the snap and its hold" % kind)

## The issue's sweep: 4th down from every LOS 12..89 at 4th & 3 and 4th & 8, 7v7 bots on both sides
## (the bots' own punt / FG call), each kick run until it's blocked or past the block window. One
## world for all of it, so every play is a new formation and rolls again. `share` overrides both
## teams' kick_block (< 0: Normal's). Returns {kicks, punts, fgs, calls, blocks, uncalled: blocks
## on a kick the defense didn't call one on}.
func _sweep(share: float) -> Dictionary:
	var w := World.new()
	Roster.new().build(w)
	var m := Match.new(w)
	var ai := AI.new()
	if share >= 0.0:
		for t in 2:
			ai.profiles[t] = ai.profiles[t].merged({"kick_block": share}, true)
	var out := {"kicks": 0, "punts": 0, "fgs": 0, "calls": 0, "blocks": 0, "uncalled": 0}
	# Counted from World state, not w.event: a handler holding `w` would be a reference cycle (a leak at exit).
	for los in range(12, 90):
		for dist in [3.0, 8.0]:
			m.start(0, float(los))
			m.downs.down = 4
			m.downs.first_down_y = minf(float(los) + dist, m.goal())
			m._setup_formation()
			for a in w.athletes:
				a.move_charge = 2.0   # fresh legs, as between plays of a game: running refills the dash meter,
				a.stamina = 1.0       # the huddle and the walk to the line the sprint (no presnap here)
				a.sprint_locked = false
			m.call_kick(AI.fourth_down_call(w.los_y, m.goal(), w.field.endzone_depth, dist))
			w.snap()
			var called := KickRush.goes(w, w.kicker(), ai.profiles[1]["kick_block"])
			for i in 90:
				w.step(ai.think(w, []), DT)
				if w.phase == World.Phase.DEAD or w.kick_blocked or (w.kicked and Vector2(w.ball.position.x, w.ball.position.y).distance_to(w.kick_spot) > T.KICK_BLOCK_WINDOW):
					break
			if w.kicked:
				out["kicks"] += 1
				out["punts" if w.kick_play == "punt" else "fgs"] += 1
				out["calls"] += 1 if called else 0
				out["blocks"] += 1 if w.kick_blocked else 0
				out["uncalled"] += 1 if w.kick_blocked and not called else 0
	return out

## Target: Normal blocks about 2 % of punts and field goals (the NFL blocks about 1 % of punts and
## 2 % of field goals): its share of block calls (the hash, measured over 4000 plays above) times
## how often a call beats the bots' protection (here, every kick a call). With Normal's own share
## the sweep only blocks on a call. 156 kicks is too few to pin 2 % directly (3 expected calls).
func test_bots_block_a_few_percent_of_kicks() -> void:
	var all := _sweep(1.0)
	print("    #914 sweep, every kick a block call: %s" % [all])
	assert_eq(all["kicks"], 156, "every 4th down kicked")
	var converted: float = all["blocks"] / float(all["kicks"])
	assert_true(converted >= 0.9 and all["punts"] > 0 and all["fgs"] > 0, "a block call blocks the bots' punts and field goals (%d of %d)" % [all["blocks"], all["kicks"]])
	var rate: float = BotDifficulty.profile("normal")["kick_block"] * converted
	assert_true(rate >= 0.01 and rate <= 0.03, "Normal blocks 1-3 %% of kicks (%.1f %%)" % (rate * 100.0))
	var normal := _sweep(-1.0)
	print("    #914 sweep, Normal: %s" % [normal])
	assert_true(normal["uncalled"] == 0 and normal["blocks"] <= normal["calls"], "no block without a call: rushers that pursue still never block (%s)" % [normal])
