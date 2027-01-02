extends "res://tests/test_case.gd"
## #264 bot difficulty: Normal is today's bots, Easy/Hard move each knob (decision timing,
## coverage tightness, throw accuracy) the right way, and repeated deterministic all-bot
## games under the same conditions order the profiles Hard > Normal > Easy.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const AI := preload("res://src/sim/ai.gd")
const BotDifficulty := preload("res://src/sim/bot_difficulty.gd")
const T := preload("res://src/sim/tuning.gd")
const DT := Tick.DT
## Same 7v7 situations for every matchup (midfield to the opponent's 20, every 2 yd, #208).
## Play each spot twice: once with the default opening and once with a different point in the
## usual bot play rotation (#720). Both sides drive from each spot with the same opening.
const SPOTS := [50.0, 52.0, 54.0, 56.0, 58.0, 60.0, 62.0, 64.0, 66.0, 68.0, 70.0, 72.0, 74.0, 76.0, 78.0, 80.0]
const OPENING_VARIANTS := [1, 2, 3, 4, 5]
const DRIVE_SECONDS := 90.0
## Drives skip most of the huddle (play calls happen on the first presnap tick) to keep the run short.
const QUICK_SNAP := 0.2

func test_normal_is_todays_constants() -> void:
	var n := BotDifficulty.profile("normal")
	assert_eq(n["read_delay"], 0.0, "normal read delay")
	assert_eq(n["cover_reaction"], T.AI_COVER_REACTION, "normal reaction")
	assert_eq(n["cover_trail"], T.AI_COVER_TRAIL, "normal trail")
	assert_eq(n["throw_miss"], 0.0, "normal miss")
	assert_eq(n["pass_power"], T.AI_QB_PASS_POWER, "normal power")
	assert_eq(n["read_memory"], 4, "normal line reads weigh the #840 memory (#902)")
	assert_eq(n["read_lean"], 0, "normal linemen add no habit lean (#952)")
	assert_eq(n["curls_read"], T.AI_QB_CURLS_COVER_2_READS[1], "normal QB reads Cover 2 under the curl early too (#988)")
	assert_eq(AI.new().profiles, [n, n], "a new AI is Normal on both teams")
	assert_eq(BotDifficulty.miss(n, 25.0, 2.0), Vector2.ZERO, "normal never misses")

func test_easy_and_hard_move_every_knob() -> void:
	var e := BotDifficulty.profile("easy")
	var n := BotDifficulty.profile("normal")
	var h := BotDifficulty.profile("hard")
	assert_true(e["read_delay"] > n["read_delay"] and n["read_delay"] > h["read_delay"], "decision timing: easy slow, hard fast")
	assert_true(e["cover_reaction"] > n["cover_reaction"] and n["cover_reaction"] > h["cover_reaction"], "coverage reaction")
	assert_true(e["cover_trail"] > n["cover_trail"] and n["cover_trail"] > h["cover_trail"], "coverage cushion")
	assert_true(e["throw_miss"] > n["throw_miss"], "easy misses throws")
	assert_true(h["pass_power"] > n["pass_power"], "hard throws with more zip")
	assert_true(e["chasers"] < n["chasers"], "easy: fewer defenders break on a thrown ball")
	assert_true(h["zone_squeeze"] > n["zone_squeeze"], "hard: zone defenders squeeze the nearest receiver")
	assert_true(e["moves"] < n["moves"] and n["moves"] < h["moves"], "carrier moves (#208): easy fewer, hard more")
	assert_true(e["read_memory"] < n["read_memory"] and n["read_memory"] <= h["read_memory"],
		"easy linemen weigh fewer of your last reads (#902)")
	assert_true(h["read_lean"] > n["read_lean"] and n["read_lean"] == e["read_lean"], "hard linemen answer a habit (#952)")
	var curl := func(p): return p["curls_read"] - p["read_delay"]   # how early the Curls v Cover 2 read starts, all told
	assert_true(curl.call(h) > curl.call(n) and curl.call(n) > curl.call(e), "Curls v Cover 2 read: hard earliest, easy latest (#951, #988)")
	var m := BotDifficulty.miss(e, 25.0, 2.0)
	assert_true(m.length() > 0.0 and m.length() <= e["throw_miss"], "easy miss within its range (%.2f)" % m.length())
	assert_eq(BotDifficulty.miss(e, 25.0, 2.0), m, "misses are deterministic")

func test_unknown_level_reads_as_normal() -> void:
	assert_eq(BotDifficulty.normalize("HARD"), "hard", "case-insensitive")
	assert_eq(BotDifficulty.normalize("insane"), "normal", "unknown -> normal")
	assert_eq(BotDifficulty.normalize(true), "normal", "bare flag -> normal")
	var ai := AI.new()
	ai.set_difficulty("hard", 1)
	assert_eq(ai.profiles[0]["level"], "normal", "team 0 untouched")
	assert_eq(ai.profiles[1]["level"], "hard", "team 1 set")
	ai.set_difficulty("easy")
	assert_eq([ai.profiles[0]["level"], ai.profiles[1]["level"]], ["easy", "easy"], "both teams")

## An all-bot game with Normal set explicitly is the same game as the default AI, frame for frame.
func test_explicit_normal_is_bit_identical() -> void:
	var a := _game("", "", 25.0, 60.0)
	var b := _game("normal", "normal", 25.0, 60.0)
	assert_eq(b["trace"], a["trace"], "same ball path")
	assert_eq(b["score"], a["score"], "same score")

## Repeated deterministic bot games under the same conditions for every matchup.
func test_win_rate_ordering() -> void:
	var hard_easy := _series("hard", "easy")
	var hard_normal := _series("hard", "normal")
	var normal_easy := _series("normal", "easy")
	print("    difficulty series (%d shootouts per matchup): Hard v Easy %s, Hard v Normal %s, Normal v Easy %s" % [
		SPOTS.size() * 2, str(hard_easy), str(hard_normal), str(normal_easy)])
	assert_true(hard_easy["wins"] > hard_easy["losses"], "Hard beats Easy more often %s" % str(hard_easy))
	assert_true(hard_normal["wins"] > hard_normal["losses"], "Hard beats Normal more often %s" % str(hard_normal))
	assert_true(normal_easy["wins"] > normal_easy["losses"], "Normal beats Easy more often %s" % str(normal_easy))
	# Margins are noisy: with Line Play 2.0 (#517) Hard v Normal outscored Hard v Easy (+15 vs +9) over
	# 8 spots while every win ordering held, and #208's carrier moves left Hard v Easy +6 against Normal v
	# Easy +9 there. Keep the stable part: Hard does more to Easy than Normal does.
	assert_true(hard_easy["margin"] > normal_easy["margin"], "Hard beats Easy by more than Normal does")
	# #951: a clear edge over Normal, not a coin flip. #839's jukes took the early pressure that bailed
	# bot QBs out of 7v7 Curls v Cover 2 picks and Hard v Normal fell to 10-8; Hard's `curls_read`
	# gives it back (17-5 on 2026-12-30; every `curls_read` from 1.0 to 1.5 s won at least twice as often).
	# #988 gave Normal and Easy their own curl reads: 15-6 (+42), Normal `curls_read` 0.75 to 1.25 s all 15-16 wins.
	assert_true(hard_normal["wins"] >= 2 * hard_normal["losses"], "Hard wins at least twice as often as Normal %s" % str(hard_normal))

## Each side drives against the other's defense. The side that scores more wins.
func _series(a: String, b: String) -> Dictionary:
	var out := {"wins": 0, "losses": 0, "margin": 0}
	for i in SPOTS.size():
		var los: float = SPOTS[i]
		for opening in [0, OPENING_VARIANTS[i % OPENING_VARIANTS.size()]]:
			var margin := _drive(a, b, los, opening) - _drive(b, a, los, opening)
			out["margin"] += margin
			out["wins"] += int(margin > 0)
			out["losses"] += int(margin < 0)
	return out

## Points one deterministic all-bot drive scores: team 0 (`off`) from `los` against team 1
## (`def`) until a score, a punt or a turnover (a safety counts against the offense).
func _drive(off: String, def: String, los: float, opening: int) -> int:
	var w := World.new()
	Roster.new().build(w)
	var m := Match.new(w)
	m.start(0, los)
	var ai := AI.new()
	ai.set_difficulty(off, 0)
	ai.set_difficulty(def, 1)
	ai._calls = opening   # begin partway through the normal deterministic play rotation
	var dead_t := 0.0
	for i in int(DRIVE_SECONDS / DT):
		m.tick(DT)
		ai.presnap_tick(w, [], DT, m.downs.down, m.downs.distance(), QUICK_SNAP)
		w.step(ai.think(w, []), DT)
		if m.score != [0, 0]:
			return m.score[0] - m.score[1]
		if w.phase == World.Phase.DEAD:
			dead_t += DT
			if dead_t > 0.5:
				m.next_play()
				dead_t = 0.0
				if w.offense_team != 0:
					return 0
	return 0

## One deterministic all-bot game (team 0 receives the opening snap at `los`).
func _game(l0: String, l1: String, los: float, seconds: float) -> Dictionary:
	var w := World.new()
	Roster.new().build(w)
	var m := Match.new(w)
	m.start(0, los)
	var ai := AI.new()
	if l0 != "":
		ai.set_difficulty(l0, 0)
	if l1 != "":
		ai.set_difficulty(l1, 1)
	var trace := PackedVector3Array()
	var dead_t := 0.0
	for i in int(seconds / DT):
		m.tick(DT)
		ai.presnap_tick(w, [], DT, m.downs.down, m.downs.distance())
		w.step(ai.think(w, []), DT)
		if i % 30 == 0:
			trace.append(w.ball.position)
		if w.phase == World.Phase.DEAD:
			dead_t += DT
			if dead_t > 0.5:
				m.next_play()
				dead_t = 0.0
				if m.is_final():
					break
	return {"score": m.score.duplicate(), "trace": trace}
