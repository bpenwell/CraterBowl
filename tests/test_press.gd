extends "res://tests/test_case.gd"
## DB press / jam (#35, src/sim/press.gd; docs/features/defense.md "Press and jam"): a defender's
## Grab press winds up JAM_WINDUP and jams the nearest receiver in reach at the line (a STUMBLE);
## a dash or spin through the windup releases (the defender stumbles); one try a play; bounded cost.

const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Press := preload("res://src/sim/press.gd")
const AI := preload("res://src/sim/ai.gd")
const BotDifficulty := preload("res://src/sim/bot_difficulty.gd")
const T := preload("res://src/sim/tuning.gd")
const R := Athlete.Role
const S := Athlete.Stumble
const DT := Tick.DT
const CX := 26.0
const LOS := 25.0
const QB := 0
const WR := 1
const CB := 2
const DL := 3

var events: Array = []

## QB 0 holds the ball behind the line; WR 1 on the line; CB 2 pressing him 1 yd off; DL 3 far away.
func _world(cb_gap := 1.0) -> World:
	events.clear()
	var w := World.new()
	w.los_y = LOS
	w.add_athlete(0, R.QB, Vector2(CX, LOS - 5.0))
	w.add_athlete(0, R.WR, Vector2(CX - 10.0, LOS - 0.5))
	w.add_athlete(1, R.CB, Vector2(CX - 10.0, LOS - 0.5 + cb_gap))
	w.add_athlete(1, R.DL, Vector2(CX + 15.0, LOS + 1.0))
	w.event.connect(func(n, d): if n == "jam": events.append(d))
	w.start_live_with(QB)
	return w

func _step(w: World, inputs: Dictionary, ticks: int) -> void:
	for i in ticks:
		w.step(inputs, DT)

func test_press_winds_up_then_jams_the_receiver_in_reach() -> void:
	var w := _world()
	var cb := w.get_athlete(CB)
	var wr := w.get_athlete(WR)
	_step(w, {CB: {"block": true}}, 1)
	assert_eq(cb.jam_ticks, Press.windup_ticks() - 0, "the press starts the windup")
	assert_true(cb.blocking, "hands up through the windup: `blocking` rides the snapshot")
	assert_true(events.is_empty(), "no hit before the windup ends")
	_step(w, {CB: {"block": true}}, Press.windup_ticks())
	assert_eq(events.size(), 1, "one jam")
	assert_eq(events[0], {"by": CB, "id": WR, "outcome": "jam"}, "the CB jams the WR")
	assert_true(wr.is_stumbling() and wr.stumble_tier == S.STUMBLE, "a jam is a STUMBLE")
	assert_true(not cb.is_stumbling(), "the jammer keeps his feet")

func test_dash_through_the_windup_releases() -> void:
	var w := _world()
	var cb := w.get_athlete(CB)
	var wr := w.get_athlete(WR)
	_step(w, {CB: {"block": true}}, 5)
	assert_true(w.evade(WR, false, Vector2(1, 1).normalized()), "the WR dashes during the windup")
	_step(w, {}, Press.windup_ticks())
	assert_eq(events.size(), 1, "one outcome")
	assert_eq(events[0]["outcome"], "release", "a dash at the hit beats the jam")
	assert_true(not wr.is_stumbling(), "the receiver runs free")
	assert_true(cb.is_stumbling() and cb.stumble_tier == S.STUMBLE, "the beaten defender stumbles")

func test_spin_also_releases() -> void:
	var w := _world()
	_step(w, {CB: {"block": true}}, Press.windup_ticks() - 3)
	assert_true(w.spin(WR, 1), "the WR spins late in the windup")
	_step(w, {}, 4)
	assert_eq(events.size(), 1, "one outcome")
	assert_eq(events[0]["outcome"], "release", "a spin at the hit beats the jam")

func test_whiff_out_of_reach_or_past_the_zone() -> void:
	var w := _world(3.0)
	_step(w, {CB: {"block": true}}, Press.windup_ticks() + 1)
	assert_eq(events.size(), 1, "the try still resolves")
	assert_eq(events[0], {"by": CB, "id": -1, "outcome": "whiff"}, "nobody in reach: a whiff")
	assert_true(w.get_athlete(CB).stumble_tier == S.BOBBLE, "a whiff costs the defender a bobble")
	w = _world()
	w.get_athlete(WR).position.y = LOS + T.JAM_DEPTH + 0.5
	w.get_athlete(CB).position.y = LOS + T.JAM_DEPTH + 1.5
	_step(w, {CB: {"block": true}}, Press.windup_ticks() + 1)
	assert_eq(events[0]["outcome"], "whiff", "past JAM_DEPTH the receiver can't be jammed")

func test_one_try_a_play_on_the_press_not_the_hold() -> void:
	var w := _world()
	_step(w, {CB: {"block": true}}, 60)
	assert_eq(events.size(), 1, "holding Grab is one try")
	_step(w, {}, 1)
	_step(w, {CB: {"block": true}}, 30)
	assert_eq(events.size(), 1, "a second press the same play does nothing")
	w = _world()
	w.get_athlete(CB).jam_held = true   # held through the snap
	_step(w, {CB: {"block": true}}, 30)
	assert_true(events.is_empty(), "Grab held from before the snap is not a press")

func test_who_can_jam_and_when() -> void:
	var w := _world()
	w.get_athlete(DL).position = w.get_athlete(WR).position + Vector2(0.5, 0.5)
	w.get_athlete(CB).position.x += 6.0
	_step(w, {DL: {"block": true}, WR: {"block": true}}, 30)
	assert_true(events.is_empty(), "DL and offense don't jam")
	w = _world()
	w.forward_pass_thrown = true
	_step(w, {CB: {"block": true}}, 30)
	assert_true(events.is_empty(), "no jams once a pass is thrown")
	w = _world()
	w.ball_crossed_los = true
	_step(w, {CB: {"block": true}}, 30)
	assert_true(events.is_empty(), "no jams once the ball is run past the line")

## The jam costs the receiver a step, not the route: compare a straight release with and
## without it after 2 s.
func test_cost_is_bounded() -> void:
	var gaps := []
	for jam in [false, true]:
		var w := _world()
		var cb := w.get_athlete(CB)
		cb.position += Vector2(-1.0, 1.9)   # beside his path (no collision), where a sprint meets the hit
		var inputs := {WR: {"dir": Vector2(0, 1), "sprint": true}}
		if jam:
			inputs[CB] = {"block": true}
		_step(w, inputs, 2 * Tick.RATE)
		gaps.append(w.get_athlete(WR).position.y)
		assert_eq(events.size(), 1 if jam else 0, "jam events (jam=%s)" % jam)
	var lost: float = gaps[0] - gaps[1]
	assert_true(lost > 0.5 and lost < 3.0, "a jam costs 0.5..3 yd over 2 s (%.2f)" % lost)

func test_bots_jam_on_hard_and_answer_on_normal() -> void:
	assert_eq(BotDifficulty.profile("normal")["jam"], 0.0, "Normal bots never jam: all-Normal games are unchanged")
	assert_true(BotDifficulty.profile("hard")["jam"] > 0.0, "Hard bots jam")
	assert_true(BotDifficulty.profile("normal")["release"] > 0.0, "Normal receivers answer a human's jam")
	var w := _world()
	var cb := w.get_athlete(CB)
	var wr := w.get_athlete(WR)
	assert_eq(Press.bot_input(w, cb, 1.0).get("block"), true, "a bot CB with a receiver in reach presses Grab")
	assert_true(Press.bot_input(w, cb, 0.0).is_empty(), "chance 0: never")
	_step(w, {CB: {"block": true}}, 1)
	var react := roundi(T.JAM_BOT_REACT * Tick.HZ)
	var dir := Vector2(0, 1)
	var released := false
	for i in Press.windup_ticks():
		if not released and Press.release(w, wr, 1.0, dir):
			released = true
			assert_true(i >= react - 1, "the bot receiver reacts JAM_BOT_REACT into the windup (tick %d)" % i)
		w.step({}, DT)
	assert_true(released, "a bot receiver dashes through a windup on him")
	assert_eq(events[0]["outcome"], "release", "and beats it")

## A Hard defense jams in an all-bot game; Normal bots never do.
func test_all_bot_drive_jams_only_on_hard() -> void:
	for level in ["normal", "hard"]:
		var Match := preload("res://src/sim/match.gd")
		var Roster := preload("res://src/sim/roster.gd")
		var w := World.new()
		Roster.new().build(w)
		var m := Match.new(w)
		m.start(0, 25.0)
		var ai := AI.new()
		ai.set_difficulty(level)
		var jams := {}
		w.event.connect(func(n, d): if n == "jam": jams[d["outcome"]] = jams.get(d["outcome"], 0) + 1)
		var dead_t := 0.0
		for i in 180 * Tick.RATE:
			m.tick(DT)
			ai.presnap_tick(w, [], DT, m.downs.down, m.downs.distance())
			w.step(ai.think(w, []), DT)
			if w.phase == World.Phase.DEAD:
				dead_t += DT
				if dead_t > 0.5:
					m.next_play()
					dead_t = 0.0
		var total: int = jams.values().reduce(func(s, v): return s + v, 0)
		if level == "normal":
			assert_eq(total, 0, "Normal bots: no jams (%s)" % str(jams))
		else:
			assert_true(jams.get("jam", 0) > 0 and jams.get("release", 0) > 0, "Hard bots jam and release (%s)" % str(jams))

## Trip immunity (#389) holds for jams too: two defenders on one receiver, only one hit lands.
func test_second_jam_on_the_same_receiver_is_immune() -> void:
	var w := _world()
	w.add_athlete(1, R.CB, Vector2(CX - 9.0, LOS - 0.3))   # id 4: a second press on the WR
	_step(w, {CB: {"block": true}, 4: {"block": true}}, Press.windup_ticks() + 1)
	var jams := events.filter(func(e): return e["outcome"] == "jam")
	assert_eq(jams.size(), 1, "only one jam lands (%s)" % str(events))
	assert_true(Press.target(w, w.get_athlete(4)) == null, "a receiver in his stumble's immunity is not a target")

## An engaged defender (locked with a blocker) can't start a jam.
func test_engaged_defender_cannot_jam() -> void:
	var w := _world()
	var cb := w.get_athlete(CB)
	assert_true(Press.can_jam(w, cb), "free: can jam")
	cb.engaged_with = DL
	assert_true(not Press.can_jam(w, cb), "engaged: cannot")

## The bot's roll mixes in the play serial: the same spot on later plays doesn't repeat itself.
func test_bot_jam_roll_varies_across_plays() -> void:
	var w := _world()
	var cb := w.get_athlete(CB)
	var seen := {}
	for i in 40:
		seen[Press.bot_input(w, cb, 0.5).is_empty()] = true
		cb.jam_serial += 1
	assert_eq(seen.size(), 2, "over 40 plays from one spot a 50% jam both fires and doesn't")

## #803: the bot QB doesn't throw to a receiver who is still stumbling from a jam; he waits for a
## clean one (and throws to the first clean receiver the same tick). Any other stumble is no reason to wait.
func test_bot_qb_skips_a_jammed_receiver() -> void:
	var PassingAI := preload("res://src/sim/ai_passing.gd")
	var profile := BotDifficulty.profile("hard")
	var lead := func(_w, _from, r, _p): return r.position
	for jammed in [true, false]:
		var w := _qb_world(T.AI_QB_MAX_HOLD + profile["read_delay"] - 0.1)
		var wr := w.get_athlete(WR)
		wr.trip(S.STUMBLE)
		wr.jammed = jammed
		PassingAI.decide(w, w.get_athlete(QB), profile, lead)
		if not jammed:
			assert_true(w.ball.holder_id != QB, "a stumble that isn't a jam: he still throws")
			continue
		assert_true(w.ball.holder_id == QB, "no throw to a receiver stumbling from a jam")
		wr.stumble_t = 0.0
		PassingAI.decide(w, w.get_athlete(QB), profile, lead)
		assert_true(w.ball.holder_id != QB, "throws to him once he is back on his feet")

## #803: the bot QB lets a receiver a jam LANDED on run AI_QB_JAM_DELAY past his read; a whiffed
## press (jam_used, nobody jammed) changes nothing.
func test_bot_qb_read_waits_out_a_landed_jam() -> void:
	var clean := _first_throw("")
	var landed := _first_throw("landed")
	assert_true(clean > 0.0 and clean < 4.0, "he throws on his read (%.2f)" % clean)
	assert_true(absf(landed - clean - T.AI_QB_JAM_DELAY) < 0.06, "a landed jam delays the read %.2f s (%.2f vs %.2f)" % [T.AI_QB_JAM_DELAY, landed, clean])
	assert_eq(_first_throw("whiff"), clean, "a whiffed press doesn't delay it")

## WR 1 open 3 yd past the line, the CB 40 yd off: only the read time holds the throw.
func _qb_world(play_time: float) -> World:
	var w := _world()
	w.get_athlete(WR).position = Vector2(CX - 10.0, LOS + 3.0)
	w.get_athlete(CB).position = Vector2(CX - 10.0, LOS + 40.0)
	w.play_time = play_time
	return w

## First play_time (0.05 s steps) the hard bot QB throws at; "landed" marks the WR jammed (not
## stumbling), "whiff" marks the CB's try used. -1 if he never throws.
func _first_throw(jam: String) -> float:
	var PassingAI := preload("res://src/sim/ai_passing.gd")
	var lead := func(_w, _from, r, _p): return r.position
	for i in 80:
		var w := _qb_world(i * 0.05)
		w.get_athlete(WR).jammed = jam == "landed"
		w.get_athlete(CB).jam_used = jam == "whiff"
		PassingAI.decide(w, w.get_athlete(QB), BotDifficulty.profile("hard"), lead)
		if w.ball.holder_id != QB:
			return i * 0.05
	return -1.0

## A whiff never downgrades a defender who is already stumbling (a STUMBLE stays a STUMBLE).
func test_whiff_keeps_a_worse_stumble() -> void:
	var w := _world(8.0)   # nobody in reach: the press whiffs
	var cb := w.get_athlete(CB)
	_step(w, {CB: {"block": true}}, 1)
	cb.trip(S.STUMBLE)
	_step(w, {CB: {"block": true}}, Press.windup_ticks())
	assert_eq(events.size(), 1, "the windup still lands (%s)" % str(events))
	assert_eq(events[0]["outcome"], "whiff", "a whiff")
	assert_eq(cb.stumble_tier, S.STUMBLE, "still a STUMBLE, not a BOBBLE")

## The bots' jam serial counts formations, not resets: once per setup_formation.
func test_jam_serial_bumps_once_per_formation() -> void:
	var w := _world()
	var cb := w.get_athlete(CB)
	var before: int = cb.jam_serial
	w.setup_formation(LOS)
	assert_eq(cb.jam_serial, before + 1, "one formation, one bump")
	cb.reset_state()
	assert_eq(cb.jam_serial, before + 1, "a mid-play reset (drills) doesn't bump it")

## The jammed marker is set by a landed jam only and cleared on the next formation.
func test_jammed_marker() -> void:
	var w := _world()
	var wr := w.get_athlete(WR)
	_step(w, {CB: {"block": true}}, Press.windup_ticks() + 1)
	assert_true(wr.jammed, "a landed jam marks the receiver")
	w.setup_formation(LOS)
	assert_true(not wr.jammed, "cleared for the next play")
