extends "res://tests/test_case.gd"
## Bot linemen's opening contact reads (#840, src/sim/ai_line_reads.gd; docs/design/line-play-v2.md
## Phase 5): the weights (his natural read plus counters to the opponent's recent reads), the legal
## picks (no chop in pass pro), hashed picks that repeat, the tag AI.think puts on bot linemen, and
## the outcomes the picks get from the same LinePlay.read a human gets, in a real World. #902: the
## memory comes from the bot's difficulty profile (Normal = the #840 value), so a Hard bot counters
## a read you repeat more often than an Easy one. #952: Hard adds `read_lean` to the counters of a
## habit (a LOW, HIGH or side in more than half his memory), so he counters a read you keep bringing
## more often than Normal, mixed or straight reads get Normal's weights, and Easy and Normal weigh
## every possible memory exactly as #840/#902 did (their games are unchanged). #940: the mix of outcomes bots get
## in real play is counted over 40 snaps from one formation, not over one match any change can send elsewhere.

const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const ReadAI := preload("res://src/sim/ai_line_reads.gd")
const AI := preload("res://src/sim/ai.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const T := preload("res://src/sim/tuning.gd")
const BotDifficulty := preload("res://src/sim/bot_difficulty.gd")

const H := LinePlay.Height
const S := LinePlay.Side
const O := LinePlay.Outcome
const DRIVE := LinePlay.Mode.DRIVE
const ANCHOR := LinePlay.Mode.ANCHOR
const STRAIGHT := [LinePlay.Height.MID, LinePlay.Side.MIDDLE]   # a bot's natural read, square on
const N := T.AI_READ_NATURAL_W
const NORMAL := BotDifficulty.PROFILES["normal"]   # the tests below #902 run at Normal
const K := 4   # a full Normal memory of one read: 4 reads x weight 1, the #840 values
const W := T.AI_READ_COUNTER_W
const PASS := "Verticals"
const RUN := "Inside Zone"

func _bot(id: int, speed := 5.0) -> Athlete:
	var a := Athlete.new(id, 0, Athlete.Role.OL)
	a.velocity = Vector2(0, -speed)
	return a

## `a` brought this read to his last AI_READ_MEMORY contacts.
func _seen(a: Athlete, height: int, side: int) -> void:
	for i in T.AI_READ_MEMORY:
		ReadAI.remember(a, height, side)

func test_weights_without_memory_are_the_natural_read() -> void:
	var bot := _bot(1)
	assert_eq(ReadAI.weights(bot, _bot(2), true, DRIVE, STRAIGHT, NORMAL), [[N, 0, 0], [N, 0, 0]],
		"a blocker who has seen nothing plays straight")
	assert_eq(ReadAI.weights(bot, _bot(2), false, ANCHOR, [H.MID, S.LEFT], NORMAL), [[N, 0, 0], [0, N, 0]],
		"a rusher who has seen nothing keeps the side he is moving to")

func test_each_remembered_read_weights_its_counter() -> void:
	var bot := _bot(1)
	var dipper := _bot(2)
	_seen(dipper, H.LOW, S.LEFT)   # a rusher who keeps dipping to the blocker's left
	assert_eq(ReadAI.weights(bot, dipper, true, DRIVE, STRAIGHT, NORMAL), [[N, 0, K], [N, K, 0]],
		"the blocker leans HIGH over the dip (HIGH beats LOW) and to the side he keeps taking")
	var cheater := _bot(3)
	_seen(cheater, H.MID, S.LEFT)   # a blocker who keeps grabbing MID, cheating to his left
	assert_eq(ReadAI.weights(bot, cheater, false, DRIVE, STRAIGHT, NORMAL), [[N, K, 0], [N, 0, K]],
		"the rusher leans LOW under the grab (LOW beats MID) and away from the side he cheats to")
	var jumper := _bot(4)
	_seen(jumper, H.HIGH, S.MIDDLE)
	assert_eq(ReadAI.weights(bot, jumper, false, DRIVE, STRAIGHT, NORMAL), [[N + K, 0, 0], [N, 0, 0]],
		"MID beats a jumper; a square (MIDDLE) read teaches no side")

func test_memory_keeps_the_last_reads() -> void:
	var a := _bot(1)
	for i in T.AI_READ_MEMORY + 3:
		ReadAI.remember(a, H.MID, S.MIDDLE)
	ReadAI.remember(a, H.LOW, S.RIGHT)
	assert_eq(a.read_hist.size(), T.AI_READ_MEMORY, "only the last AI_READ_MEMORY reads")
	assert_eq(a.read_hist.back(), H.LOW * 3 + S.RIGHT, "the newest read last")
	assert_eq(a.read_reps, T.AI_READ_MEMORY + 4, "every read is a rep")

func test_pass_pro_never_chops() -> void:
	var bot := _bot(1)
	var bull := _bot(2)
	_seen(bull, H.MID, S.MIDDLE)   # LOW (the chop) would counter his bull rush
	assert_eq(ReadAI.weights(bot, bull, true, ANCHOR, STRAIGHT, NORMAL)[0], [N, 0, 0], "no LOW in pass pro")
	assert_eq(ReadAI.weights(bot, bull, true, DRIVE, STRAIGHT, NORMAL)[0], [N, K, 0], "a run block may chop him")
	assert_eq(ReadAI.weights(_bot(3), _seen_by(H.MID), false, ANCHOR, STRAIGHT, NORMAL)[0], [N, K, 0],
		"a rusher may still dip in pass pro")
	var lows := {DRIVE: 0, ANCHOR: 0}
	for rep in 200:
		bot.read_reps = rep
		for mode in lows:
			if ReadAI.choose(bot, bull, true, mode, STRAIGHT, NORMAL)[0] == H.LOW:
				lows[mode] += 1
	assert_eq(lows[ANCHOR], 0, "200 pass-pro reps, no LOW pick")
	assert_true(lows[DRIVE] > 0, "the same reps on run calls do chop (%d)" % lows[DRIVE])

func _seen_by(height: int) -> Athlete:
	var a := _bot(9)
	_seen(a, height, S.MIDDLE)
	return a

func test_the_air_and_a_standing_rusher_limit_the_pick() -> void:
	var flyer := _bot(1)
	flyer.jump_t = T.JUMP_TIME
	var cheater := _bot(2)
	_seen(cheater, H.MID, S.LEFT)
	assert_eq(ReadAI.weights(flyer, cheater, false, DRIVE, [H.HIGH, S.MIDDLE], NORMAL)[0], [0, 0, 1], "in the air he stays HIGH")
	assert_eq(ReadAI.weights(_bot(3, 0.5), cheater, false, DRIVE, STRAIGHT, NORMAL)[1], [1, 0, 0],
		"a rusher slower than ENGAGE_FOE_MOVING reads MIDDLE, as a human does")

func test_picks_repeat_and_change_with_play_rep_and_athlete() -> void:
	var dipper := _bot(2)
	_seen(dipper, H.LOW, S.LEFT)
	var first := _picks(_bot(1), dipper)
	assert_eq(_picks(_bot(1), dipper), first, "same play, athlete and reps: the same picks")
	var kinds := {}
	for p in first:
		kinds[p] = true
	assert_true(kinds.size() >= 3, "40 reps mix his picks: %s" % [kinds.keys()])
	var next_play := _bot(1)
	next_play.jam_serial += 1
	assert_true(_picks(next_play, dipper) != first, "the next play draws again")
	assert_true(_picks(_bot(5), dipper) != first, "another athlete draws his own")

func _picks(bot: Athlete, opp: Athlete) -> Array:
	var out := []
	for rep in 40:
		bot.read_reps = rep
		out.append(ReadAI.choose(bot, opp, true, DRIVE, STRAIGHT, NORMAL))
	return out

func test_pick_rates_follow_the_weights() -> void:
	var bot := _bot(1)
	var fresh := _bot(2)
	var dipper := _bot(3)
	_seen(dipper, H.LOW, S.MIDDLE)
	var high := {fresh: 0, dipper: 0}
	var reps := 600
	for rep in reps:
		bot.read_reps = rep
		for opp in high:
			if ReadAI.choose(bot, opp, true, ANCHOR, STRAIGHT, NORMAL)[0] == H.HIGH:
				high[opp] += 1
	assert_eq(high[fresh], 0, "nothing seen: never HIGH")
	var want := float(K) / (N + K)
	assert_near(float(high[dipper]) / reps, want, 0.06, "HIGH over a known dipper about K/(N+K) of the time")

# ---- #902: the read weights come from the bot's difficulty profile ----

func test_levels_weigh_reads_by_their_profile() -> void:
	var dipper := _bot(2)
	_seen(dipper, H.LOW, S.LEFT)
	var lean := []
	for level in BotDifficulty.LEVELS:
		var p := BotDifficulty.profile(level)
		var k: int = p["read_memory"] * W + p["read_lean"]   # four dips to his left: a habit on Hard (#952)
		assert_eq(ReadAI.weights(_bot(1), dipper, true, DRIVE, STRAIGHT, p), [[N, 0, k], [N, k, 0]],
			"%s: his last %d reads" % [level, p["read_memory"]])
		lean.append(k)
	assert_eq(lean[1], K, "Normal keeps the #840 weights")
	assert_true(lean[0] < lean[1] and lean[1] < lean[2], "Easy leans least on a repeated read, Hard most: %s" % [lean])
	assert_true(T.AI_READ_MEMORIES.max() <= T.AI_READ_MEMORY, "read_hist keeps the longest memory a level weighs")

func test_a_short_memory_weighs_only_the_newest_reads() -> void:
	var a := _bot(2)
	_seen(a, H.LOW, S.MIDDLE)
	for i in 2:
		ReadAI.remember(a, H.HIGH, S.MIDDLE)   # he dipped twice, then jumped twice
	assert_eq(ReadAI.weights(_bot(1), a, false, DRIVE, STRAIGHT, NORMAL.merged({"read_memory": 2}, true))[0],
		[N + 2, 0, 0], "a 2-read memory only answers the jumps (MID beats HIGH)")
	assert_eq(ReadAI.weights(_bot(1), a, false, DRIVE, STRAIGHT, NORMAL)[0], [N + 2, 0, 2], "Normal still weighs the dips")

## The #902 and #952 accepts: through the same ReadAI.choose, a Hard bot picks the counter (HIGH) to a
## read the rusher repeated into his last four blocks more often than a Normal one, and Normal more
## often than Easy. Hard goes HIGH more often than not: (4 + 12) of 28.
func test_hard_counters_a_repeated_read_more_often_than_normal() -> void:
	var bot := _bot(1)
	var dipper := _bot(3)
	_seen(dipper, H.LOW, S.MIDDLE)
	var high := {"easy": 0, "normal": 0, "hard": 0}
	var reps := 600
	for rep in reps:
		bot.read_reps = rep
		for level in high:
			if ReadAI.choose(bot, dipper, true, ANCHOR, STRAIGHT, BotDifficulty.profile(level))[0] == H.HIGH:
				high[level] += 1
	print("    HIGH over a four-time dipper in %d reps: %s" % [reps, high])
	assert_true(high["easy"] < high["normal"] and high["normal"] < high["hard"], "Hard counters most, Easy least: %s" % [high])
	assert_true(high["hard"] * 2 > reps, "Hard answers the habit more often than not: %s" % [high])
	for level in high:
		var p := BotDifficulty.profile(level)
		var k: int = p["read_memory"] * W + p["read_lean"]
		assert_near(float(high[level]) / reps, float(k) / (N + k), 0.06, "%s: HIGH about k/(N+k) of the time" % level)

## #952: Hard's lean answers only a habit. Against reads that are mixed, straight (MID is no habit) or
## repeated only half the time, a Hard bot weighs and picks exactly as a Normal one.
func test_hard_reads_mixed_and_straight_reads_as_normal() -> void:
	var hard := BotDifficulty.profile("hard")
	var mixed := _bot(2)
	for r in [[H.LOW, S.LEFT], [H.MID, S.RIGHT], [H.LOW, S.MIDDLE], [H.HIGH, S.LEFT]]:
		ReadAI.remember(mixed, r[0], r[1])   # dips and the left side 2 of 4 each: at break-even, not past it
	var straight := _bot(3)
	_seen(straight, H.MID, S.MIDDLE)   # a bot's natural read four times
	var bot := _bot(1)
	for opp in [mixed, straight]:
		for blocker in [true, false]:
			for mode in [DRIVE, ANCHOR]:
				assert_eq(ReadAI.weights(bot, opp, blocker, mode, STRAIGHT, hard), ReadAI.weights(bot, opp, blocker, mode, STRAIGHT, NORMAL),
					"%s, blocker %s, mode %d: Hard weighs as Normal" % [opp.read_hist, blocker, mode])
	var same := 0
	for rep in 200:
		bot.read_reps = rep
		same += int(ReadAI.choose(bot, mixed, true, DRIVE, STRAIGHT, hard) == ReadAI.choose(bot, mixed, true, DRIVE, STRAIGHT, NORMAL))
	assert_eq(same, 200, "200 reps against mixed reads: the same picks")
	var sider := _bot(4)
	for r in [[H.MID, S.LEFT], [H.MID, S.LEFT], [H.HIGH, S.MIDDLE], [H.MID, S.LEFT]]:
		ReadAI.remember(sider, r[0], r[1])   # three of four to the left: a habit
	var lean: int = hard["read_lean"]
	assert_eq(ReadAI.weights(bot, sider, true, ANCHOR, STRAIGHT, hard), [[N + 1, 0, 0], [N, 3 + lean, 0]],
		"Hard leans to the side he keeps taking, not on one jump")

## #952: Easy and Normal carry no lean, so they weigh every possible memory of up to four reads, for a
## blocker and a rusher in both block modes, exactly as #840 did (per-read counters, the #902 memory).
## Same weights, same hashed picks: their all-bot games are the games they were.
func test_easy_and_normal_weigh_every_memory_as_before() -> void:
	var bot := _bot(1)
	var opp := _bot(2)
	var checked := 0
	for level in ["easy", "normal"]:
		var p := BotDifficulty.profile(level)
		assert_eq(p["read_lean"], 0, "%s has no habit lean" % level)
		for m in 9 * 9 * 9 * 9:
			opp.read_hist = [m % 9, m / 9 % 9, m / 81 % 9, m / 729]
			for blocker in [true, false]:
				for mode in [DRIVE, ANCHOR]:
					var want := _counter_weights(opp, blocker, mode, p["read_memory"])
					if ReadAI.weights(bot, opp, blocker, mode, STRAIGHT, p) != want:
						assert_eq(ReadAI.weights(bot, opp, blocker, mode, STRAIGHT, p), want, "%s vs %s" % [level, opp.read_hist])
						return
					checked += 1
	assert_eq(checked, 2 * 6561 * 4, "every memory matches")

## The #840 rule as written there: each remembered read adds W to every option that beats it.
func _counter_weights(opp: Athlete, blocker: bool, mode: int, memory: int) -> Array:
	var hw := [N, 0, 0]
	var sw := [N, 0, 0]
	for code in opp.read_hist.slice(-memory):
		for o in 3:
			if LinePlay.beats(o, code / 3):
				hw[o] += W
			if ReadAI._side_beats(blocker, o, code % 3):
				sw[o] += W
	if blocker and mode == ANCHOR:
		hw[H.LOW] = 0
	return [hw, sw]

func test_ai_tags_only_bot_linemen() -> void:
	var w := World.new()
	for spec in [[0, Athlete.Role.C, 26], [0, Athlete.Role.QB, 26], [0, Athlete.Role.OL, 30], [0, Athlete.Role.WR, 10],
			[1, Athlete.Role.DL, 30], [1, Athlete.Role.LB, 26], [1, Athlete.Role.CB, 10]]:
		w.add_athlete(spec[0], spec[1], Vector2(spec[2], 25.0))
	w.setup_formation(25.0)
	assert_true(w.snap(), "snap")
	for i in 30:
		w.step({}, Tick.DT)
	var inputs := AI.new().think(w, [w.find_role(1, Athlete.Role.DL).id])
	var tagged := []
	for id in inputs:
		if inputs[id].has(ReadAI.KEY):
			tagged.append(w.get_athlete(id).role)
	tagged.sort()
	assert_eq(tagged, [Athlete.Role.C, Athlete.Role.OL], "the offense's C and OL; the human DL gets no bot input")
	inputs = AI.new().think(w, [])
	assert_true(inputs[w.find_role(1, Athlete.Role.DL).id].has(ReadAI.KEY), "a bot DL is tagged")
	assert_true(not inputs[w.find_role(1, Athlete.Role.LB).id].has(ReadAI.KEY), "a LB is not a lineman")
	var ai := AI.new()
	ai.set_difficulty("hard", 0)
	ai.set_difficulty("easy", 1)
	inputs = ai.think(w, [])
	assert_eq(inputs[w.find_role(0, Athlete.Role.OL).id][ReadAI.KEY], BotDifficulty.profile("hard"), "#902: the tag is his team's profile")
	assert_eq(inputs[w.find_role(1, Athlete.Role.DL).id][ReadAI.KEY], BotDifficulty.profile("easy"), "#902: per team")

# ---- World: the picks go through LinePlay.read like a human's (World._step_blocks) ----

var events: Array = []

## A C with the ball's QB behind, an OL facing a DL 0.9 yd in front: the next step engages.
func _pair_world(play: String) -> World:
	events.clear()
	var w := World.new()
	w.add_athlete(0, Athlete.Role.C, Vector2(26, 20))
	w.add_athlete(0, Athlete.Role.QB, Vector2(26, 15))
	w.add_athlete(0, Athlete.Role.OL, Vector2(40, 24.6))
	w.add_athlete(1, Athlete.Role.DL, Vector2(40, 25.5))
	w.setup_formation(25.0)
	w.play_name = play
	w.athletes[2].position = Vector2(40, 24.6)
	w.athletes[3].position = Vector2(40, 25.5)
	w.event.connect(func(n, d): events.append([n, d]))
	w.snap()
	w.athletes[2].facing = Vector2(0, 1)
	return w

## One engage tick in a fresh pair world on `play`, the OL's and DL's read memory carried in
## `mem` ([ol hist, ol reps, dl hist, dl reps]); the bot OL reads at profile `ol_p`. Returns
## [outcome, OL's read, DL's read, mode].
func _contact(play: String, mem: Array, dl_in: Dictionary, ol_p: Dictionary = NORMAL) -> Array:
	var w := _pair_world(play)
	var ol: Athlete = w.athletes[2]
	var dl: Athlete = w.athletes[3]
	ol.read_hist = mem[0]
	ol.read_reps = mem[1]
	dl.read_hist = mem[2]
	dl.read_reps = mem[3]
	dl.velocity = Vector2(0, -5)
	w.step({2: {ReadAI.KEY: ol_p}, 3: dl_in}, Tick.DT)
	mem[1] = ol.read_reps
	mem[3] = dl.read_reps
	var outcome := -1
	for e in events:
		if e[0] == "read":
			outcome = e[1]["outcome"]
	return [outcome, ol.read_hist.back(), dl.read_hist.back(), w.block_mode()]

func _resolves_like_a_human(r: Array) -> bool:
	return r[0] == LinePlay.read(r[1] / 3, r[1] % 3, r[2] / 3, r[2] % 3, r[3])

## #1008: 8 runs of 48 reps, run and pass calls in turn, each run a pair with its own hashed draws (its reps
## start at 100 * run) and a fresh memory. The outcome floors rest on 384 reads, far under what they get
## (TIE 287, SLIP 62, CHOP 27 on main), not on one 48-rep sequence, which had a single CHOP.
func test_bot_against_bot_reads_resolve_through_the_human_read() -> void:
	var seen := {}
	for run in 8:
		var mem := [[], 100 * run, [], 100 * run]
		for rep in 48:
			var r := _contact(RUN if rep % 2 == 0 else PASS, mem, {ReadAI.KEY: NORMAL, "dir": Vector2(0, -1)})
			assert_true(_resolves_like_a_human(r), "run %d rep %d: %s is LinePlay.read of the picks" % [run, rep, r])
			if r[3] == ANCHOR:
				assert_true(r[1] / 3 != H.LOW and r[0] != O.CHOP, "run %d rep %d: no chop in pass pro (%s)" % [run, rep, r])
			var o: String = O.keys()[r[0]]
			seen[o] = seen.get(o, 0) + 1
	assert_eq(_contact(RUN, [[], 0, [], 0], {ReadAI.KEY: NORMAL, "dir": Vector2(0, -1)})[0], O.TIE,
		"two bots who have seen nothing meet square: a tie, as before #840")
	print("    reads over 8 x 48 bot pair reps: %s" % [seen])
	assert_true(seen.get("TIE", 0) >= 100 and seen.get("SLIP", 0) >= 25, "bots that remember each other mix the outcomes: %s" % [seen])
	assert_true(seen.get("CHOP", 0) >= 8, "run calls bring chops: %s" % [seen])

func test_bot_blocker_learns_a_human_dipper() -> void:
	var mem := [[], 0, [], 0]
	var dip := {World.HUMAN: true, "dir": Vector2(0, -1), "low": true}
	var outcomes := []
	for rep in 40:
		var r := _contact(PASS, mem, dip)
		assert_eq(r[2], H.LOW * 3 + S.MIDDLE, "rep %d: the human's read is his input, never a pick" % rep)
		assert_true(_resolves_like_a_human(r), "rep %d: %s is LinePlay.read of the picks" % [rep, r])
		outcomes.append(r[0])
	assert_eq(outcomes[0], O.SLIP, "a fresh bot grabs MID and the dip beats it")
	var wins := outcomes.count(O.WIN)
	assert_true(wins > 0 and outcomes.slice(1).count(O.WIN) == wins, "after one dip the bot goes HIGH over some (%d WIN)" % wins)
	assert_eq(wins + outcomes.count(O.SLIP), outcomes.size(), "a bot never chops in pass pro: WIN or SLIP only")

## #902 and #952 through World: the same reps against a human who keeps dipping, with only the bot
## blocker's tagged profile changed. Hard goes HIGH over the dip (a WIN) more often than Normal, and
## Normal more often than Easy. #1014: 8 runs of 60 dips per level, each run with its own hashed draws
## (reps start at 100 * run) and a fresh memory, so the order holds by a margin over 480 reps (main: Easy 77,
## Normal 115, Hard 273), not by one 60-rep sequence (it had Easy 9, Normal 12).
func test_hard_bot_blocker_beats_a_dipper_more_often_than_normal() -> void:
	var dip := {World.HUMAN: true, "dir": Vector2(0, -1), "low": true}
	var wins := {}
	for level in ["easy", "normal", "hard"]:
		wins[level] = 0
		for run in 8:
			var mem := [[], 100 * run, [], 100 * run]
			for rep in 60:
				if _contact(PASS, mem, dip, BotDifficulty.profile(level))[0] == O.WIN:
					wins[level] += 1
	print("    bot WINs over 8 x 60 human dips: %s" % [wins])
	assert_true(wins["easy"] > 0 and wins["normal"] >= wins["easy"] + 15 and wins["hard"] >= wins["normal"] + 60,
		"8 x 60 dips each, bot WINs: %s" % [wins])

func test_repeated_match_repeats_every_read() -> void:
	var first := _match_reads()
	assert_true(first.size() > 20, "the match has contact reads: %d" % first.size())
	assert_eq(_match_reads(), first, "same match, same reads, tick for tick")

## #940: the mix of reads bot linemen bring, over 40 snaps of a 7v7 from one formation, run and pass
## calls in turn, AI.think driving both teams through World and read memory carried snap to snap as in
## a match. Every snap starts over from the formation, so what a game does between snaps (the clock,
## field position, kicks) can't move it, and the floors sit far under what it gets (TIE 61, SLIP 26,
## CHOP 11 on main at #940). It used to count one match's outcomes, which had a single CHOP in 90 s.
func test_bot_linemen_mix_their_reads_snap_after_snap() -> void:
	var w := World.new()
	Roster.new().build(w, 7)
	var ai := AI.new()
	var seen := {RUN: {}, PASS: {}}
	var play := [RUN]
	w.event.connect(func(n, d):
		if n == "read":
			var o: String = O.keys()[d["outcome"]]
			seen[play[0]][o] = seen[play[0]].get(o, 0) + 1)
	for snap in 40:
		play[0] = RUN if snap % 2 == 0 else PASS
		w.setup_formation(25.0)
		assert_true(w.call_play(play[0]) and w.snap(), "snap %d: %s" % [snap, play[0]])
		for i in Tick.RATE:
			w.step(ai.think(w, []), Tick.DT)
	print("    reads over 40 bot snaps: %s" % [seen])
	var ties: int = seen[RUN].get("TIE", 0) + seen[PASS].get("TIE", 0)
	var slips: int = seen[RUN].get("SLIP", 0) + seen[PASS].get("SLIP", 0)
	assert_true(ties >= 20 and slips >= 8, "square hits tie, a side or a dip slips: %s" % [seen])
	assert_true(seen[RUN].get("CHOP", 0) >= 4, "run blockers chop: %s" % [seen])
	assert_true(not seen[PASS].has("CHOP"), "pass pro never chops: %s" % [seen])

## [tick, blocker, defender, outcome] of every read in 90 s of an all-bot 7v7 (#914 had made it 180 s for
## the variety check, which is its own test now, #940).
func _match_reads() -> Array:
	var w := World.new()
	Roster.new().build(w, 7)
	var m := Match.new(w)
	m.start(0, 25.0)
	var ai := AI.new()
	var reads := []
	var tick := [0]
	w.event.connect(func(n, d):
		if n == "read":
			reads.append([tick[0], d["blocker"], d["defender"], d["outcome"]]))
	var dead_t := 0.0
	for i in int(90.0 * Tick.HZ):
		tick[0] = i
		m.tick(Tick.DT)
		ai.presnap_tick(w, [], Tick.DT, m.downs.down, m.downs.distance())
		w.step(ai.think(w, []), Tick.DT)
		if w.phase == World.Phase.DEAD:
			dead_t += Tick.DT
			if dead_t > 0.5:
				m.next_play()
				dead_t = 0.0
	return reads
