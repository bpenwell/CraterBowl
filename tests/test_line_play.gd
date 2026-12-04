extends "res://tests/test_case.gd"
## Line Play 2.0 contact read (#518, docs/design/line-play-v2.md): LinePlay.read over every
## height x side combination, the height / side inputs, and each outcome in a real World.

const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const P := preload("res://src/net/protocol.gd")
const T := preload("res://src/sim/tuning.gd")
const DT := 1.0 / 60.0

const L := LinePlay.Height.LOW
const M := LinePlay.Height.MID
const H := LinePlay.Height.HIGH
const SIDES := [LinePlay.Side.MIDDLE, LinePlay.Side.LEFT, LinePlay.Side.RIGHT]
const O := LinePlay.Outcome
const RUN := "Inside Zone"   # a run call

## Height results that don't depend on side: [blocker, rusher] -> outcome. Equal heights go to sides.
const BY_HEIGHT := {
	[L, M]: O.CHOP, [M, H]: O.FLIP, [H, L]: O.WIN,      # blocker wins
	[M, L]: O.SLIP, [H, M]: O.SLIP, [L, H]: O.HURDLE,   # rusher wins
}

func _side_rule(bs: int, rs: int) -> int:
	return O.SLIP if rs != LinePlay.Side.MIDDLE and rs != bs else O.TIE

func test_read_table_every_height_and_side() -> void:
	var n := 0
	for bh in [L, M, H]:
		for rh in [L, M, H]:
			for bs in SIDES:
				for rs in SIDES:
					var want: int = BY_HEIGHT.get([bh, rh], _side_rule(bs, rs)) if bh != rh else _side_rule(bs, rs)
					assert_eq(LinePlay.read(bh, bs, rh, rs), want, "read(b %d/%d, r %d/%d)" % [bh, bs, rh, rs])
					n += 1
	assert_eq(n, 81, "every combination")

func test_side_rule_spelled_out() -> void:
	var S := LinePlay.Side
	assert_eq(LinePlay.read(M, S.MIDDLE, M, S.MIDDLE), O.TIE, "straight on: tie")
	assert_eq(LinePlay.read(M, S.LEFT, M, S.LEFT), O.TIE, "blocker mirrors the rusher: tie")
	assert_eq(LinePlay.read(M, S.LEFT, M, S.RIGHT), O.SLIP, "rusher goes where the blocker isn't")
	assert_eq(LinePlay.read(M, S.MIDDLE, M, S.RIGHT), O.SLIP, "a set blocker loses the side to a committed rusher")
	assert_eq(LinePlay.read(M, S.RIGHT, M, S.MIDDLE), O.TIE, "blocker guesses wrong, rusher straight: tie")

func test_anchor_mode_has_no_chop() -> void:
	var S := LinePlay.Side
	var A := LinePlay.Mode.ANCHOR
	assert_eq(LinePlay.read(L, S.MIDDLE, M, S.MIDDLE, A), O.TIE, "LOW reads as MID: tie, not chop")
	assert_eq(LinePlay.read(L, S.MIDDLE, H, S.MIDDLE, A), O.FLIP, "LOW-as-MID catches a jumper")
	assert_eq(LinePlay.read(L, S.MIDDLE, L, S.MIDDLE, A), O.SLIP, "LOW-as-MID loses to a dip")
	assert_eq(LinePlay.read(L, S.MIDDLE, M, S.MIDDLE), O.CHOP, "DRIVE (default) allows the chop")

func test_height_and_side_inputs() -> void:
	assert_eq(LinePlay.height(false, false), M, "neither: MID")
	assert_eq(LinePlay.height(true, false), L, "Low held: LOW")
	assert_eq(LinePlay.height(false, true), H, "jumping: HIGH")
	assert_eq(LinePlay.height(true, true), H, "in the air beats Low")
	var axis := Vector2(0, 1)   # blocker faces +y: his right is +x
	assert_eq(LinePlay.side(Vector2(1, 0), axis), LinePlay.Side.RIGHT, "+x is the blocker's right")
	assert_eq(LinePlay.side(Vector2(-1, 0), axis), LinePlay.Side.LEFT, "-x is his left")
	assert_eq(LinePlay.side(Vector2(0.3, -1).normalized(), axis), LinePlay.Side.MIDDLE, "inside the deadzone")
	assert_eq(LinePlay.side(Vector2(0.5, -1).normalized(), axis), LinePlay.Side.RIGHT, "past the deadzone")
	assert_eq(LinePlay.side(Vector2(1, 0), axis, T.ENGAGE_FOE_MOVING - 0.1), LinePlay.Side.MIDDLE, "standing rusher: MIDDLE")
	assert_eq(LinePlay.side(Vector2(1, 0), Vector2(0, -1)), LinePlay.Side.LEFT, "frame turns with the blocker")

func test_read_is_deterministic() -> void:
	var a := _pair_world()
	var b := _pair_world()
	var inp := {3: {"dir": Vector2(0.8, -0.6), "sprint": true}}
	for i in 30:
		a.step(inp, DT)
		b.step(inp, DT)
	assert_eq(a.athletes[3].last_read, b.athletes[3].last_read, "same inputs, same read")
	assert_eq(a.athletes[3].position, b.athletes[3].position, "same outcome")

# ---- World: each outcome where the engagement forms (World._step_blocks) ----

var events: Array = []

## A C with the ball's QB behind, a bot OL facing a DL 0.9 yd in front: the next step engages.
## `play` is the call: the default pass call blocks ANCHOR, RUN (a run call) blocks DRIVE (#520).
func _pair_world(play := "Verticals") -> World:
	events.clear()
	var w := World.new()
	w.add_athlete(0, Athlete.Role.C, Vector2(26, 20))
	w.add_athlete(0, Athlete.Role.QB, Vector2(26, 15))
	w.add_athlete(0, Athlete.Role.OL, Vector2(40, 24.6))
	w.add_athlete(1, Athlete.Role.DL, Vector2(40, 25.5))
	w.setup_formation(25.0)
	w.play_name = play   # no RB to hand to, so set the call directly (call_play needs one)
	w.athletes[2].position = Vector2(40, 24.6)
	w.athletes[3].position = Vector2(40, 25.5)
	w.event.connect(func(n, d): events.append([n, d]))
	w.snap()
	w.athletes[2].facing = Vector2(0, 1)
	return w

func _read_event() -> Dictionary:
	for e in events:
		if e[0] == "read":
			return e[1]
	return {}

## One engage tick. ol / dl inputs; `dl_moving` gives the DL a run-up velocity along his dir.
func _contact(ol_in: Dictionary, dl_in: Dictionary, dl_jump := false, play := "Verticals") -> World:
	var w := _pair_world(play)
	var dl: Athlete = w.athletes[3]
	if dl_in.has("dir"):
		dl.velocity = dl_in["dir"] * 5.0
	if dl_jump:
		dl.jump_t = T.JUMP_TIME
	w.step({2: ol_in, 3: dl_in}, DT)
	return w

func test_tie_grabs_at_zero_leverage() -> void:
	var w := _contact({}, {"dir": Vector2(0, -1)})
	var dl: Athlete = w.athletes[3]
	assert_eq(_read_event().get("outcome"), O.TIE, "straight on, both MID")
	assert_eq(dl.engaged_with, 2, "grab: engaged")
	assert_eq(dl.leverage, 0.0, "tie starts the bar at 0")
	assert_eq([w.athletes[2].last_read, dl.last_read], [O.TIE, O.TIE], "both sides remember the read")

func test_blocker_win_grabs_with_leverage() -> void:
	# A dipping rusher (LOW) caught by a blocker in the air is the HIGH > LOW win.
	var w := _pair_world()
	var ol: Athlete = w.athletes[2]
	var dl: Athlete = w.athletes[3]
	ol.jump_t = T.JUMP_TIME
	dl.velocity = Vector2(0, -5)
	w.step({3: {"dir": Vector2(0, -1), "low": true}}, DT)
	assert_eq(_read_event().get("outcome"), O.WIN, "HIGH beats LOW")
	assert_eq(dl.engaged_with, 2, "grab")
	assert_near(dl.leverage, T.READ_WIN_LEVERAGE, 0.0001, "winner starts +0.4")

func test_chop_knocks_the_rusher_down() -> void:
	var w := _contact({"low": true}, {"dir": Vector2(0, -1)}, false, RUN)   # chops need a run call (#520)
	var dl: Athlete = w.athletes[3]
	assert_eq(_read_event().get("outcome"), O.CHOP, "LOW beats MID")
	assert_eq(dl.engaged_with, -1, "no engagement")
	assert_true(dl.is_grounded() and absf(dl.recover_t - T.CHOP_DOWN) < 0.05, "rusher down for CHOP_DOWN (%.2f)" % dl.recover_t)
	assert_true(not events.any(func(e): return e[0] == "block"), "no block event")

func test_flip_catches_a_jumper() -> void:
	var w := _contact({}, {"dir": Vector2(0, -1)}, true)
	var dl: Athlete = w.athletes[3]
	assert_eq(_read_event().get("outcome"), O.FLIP, "MID beats HIGH")
	assert_eq(dl.engaged_with, -1, "no engagement")
	assert_true(dl.is_grounded() and dl.recover_t > T.CHOP_DOWN, "rusher down for FLIP_DOWN (%.2f)" % dl.recover_t)
	w.step({}, DT)
	assert_true(not dl.is_jumping(), "knocked out of the air")

func test_hurdle_frees_the_rusher_and_grounds_the_blocker() -> void:
	var w := _contact({"low": true}, {"dir": Vector2(0, -1)}, true, RUN)
	var ol: Athlete = w.athletes[2]
	var dl: Athlete = w.athletes[3]
	assert_eq(_read_event().get("outcome"), O.HURDLE, "HIGH over a chop")
	assert_eq(dl.engaged_with, -1, "rusher free")
	assert_true(dl.burst_t > 0.0 and dl.immune_t > 0.0, "burst and immunity")
	assert_true(ol.is_grounded() and absf(ol.recover_t - T.CHOP_MISS_DOWN) < 0.05, "blocker grounded CHOP_MISS_DOWN")

func test_slip_frees_the_rusher_with_a_burst() -> void:
	var w := _contact({}, {"dir": Vector2(0.8, -0.6)})   # rusher cuts to the blocker's right
	var ol: Athlete = w.athletes[2]
	var dl: Athlete = w.athletes[3]
	assert_eq(_read_event().get("outcome"), O.SLIP, "went where the blocker isn't")
	assert_eq(dl.engaged_with, -1, "no engagement")
	assert_true(absf(dl.burst_t - T.SHED_BURST_TIME) < 0.05, "SHED_BURST running (%.2f)" % dl.burst_t)
	assert_true(ol.immune_t > T.BLOCK_IMMUNITY, "blocker beaten: can't re-engage yet")
	w.step({3: {"dir": Vector2(0.8, -0.6)}}, DT)
	assert_eq(dl.engaged_with, -1, "no instant re-engage")

func test_mirrored_side_ties() -> void:
	# A human holding Grab keeps his facing while he steps across; a bot would turn and not engage.
	var w := _contact({"dir": Vector2(1, 0), "block": true, World.HUMAN: true}, {"dir": Vector2(0.8, -0.6)})   # both to his right
	assert_eq(_read_event().get("outcome"), O.TIE, "the blocker mirrored")
	assert_eq(w.athletes[3].engaged_with, 2, "grab")

func test_burst_speeds_the_rusher_up() -> void:
	var a := Athlete.new(0, 1, Athlete.Role.DL, Vector2(20, 30))
	var b := Athlete.new(1, 1, Athlete.Role.DL, Vector2(30, 30))
	b.burst_t = T.SHED_BURST_TIME
	for i in 20:
		a.step(Vector2(0, -1), true, DT)
		b.step(Vector2(0, -1), true, DT)
	assert_true(b.speed() > a.speed() * 1.2, "burst runs %.2f vs %.2f" % [b.speed(), a.speed()])
	for i in 30:
		b.step(Vector2(0, -1), true, DT)
	assert_eq(b.burst_t, 0.0, "burst runs out")

func test_read_and_burst_ride_the_snapshot() -> void:
	var w := _contact({}, {"dir": Vector2(0.8, -0.6)})
	var m := preload("res://src/sim/match.gd").new(w)
	var snap := P.encode_snapshot(m, 1)
	var copy := Athlete.new(3, 1, Athlete.Role.DL)
	P.apply_athlete_state(copy, snap, 3)
	assert_eq(copy.last_read, O.SLIP, "read outcome round-trips")
	assert_true(absf(copy.burst_t - w.athletes[3].burst_t) <= 1.0 / 60.0 + 0.0001, "burst ticks round-trip")
	for outcome in range(O.size()):
		w.athletes[3].last_read = outcome
		P.apply_athlete_state(copy, P.encode_snapshot(m, 1), 3)
		assert_eq(copy.last_read, outcome, "outcome %d fits the 3 bits" % outcome)
		assert_eq(copy.role, Athlete.Role.DL, "role untouched")
		assert_true(copy.dive_t == 0.0, "dive bits untouched")
	w.athletes[3].last_read = 0
	w.athletes[3].burst_t = 0.0
	var plain := var_to_bytes(P.encode_snapshot(m, 1)).size()
	w.athletes[3].last_read = O.SLIP
	w.athletes[3].burst_t = T.SHED_BURST_TIME
	assert_eq(var_to_bytes(P.encode_snapshot(m, 1)).size(), plain, "the read and the burst cost no snapshot bytes (#193)")

# ---- #519 leverage bar ----

## A human OL holding Grab ties a standing DL: engaged, bar at 0.
func _engaged(play := "Verticals") -> World:
	var w := _pair_world(play)
	w.step({2: _grab(Vector2.ZERO)}, DT)
	assert_eq(w.athletes[3].engaged_with, 2, "engaged on a tie")
	return w

func _grab(dir: Vector2) -> Dictionary:
	return {"dir": dir, "block": true, World.HUMAN: true}

## Rusher flicks right / left every 6 ticks; `mirror` = the blocker follows each flick.
func _juke_run(w: World, mirror: bool, ticks: int) -> int:
	for t in ticks:
		var s := 1.0 if floori(t / 6.0) % 2 == 0 else -1.0
		w.step({2: _grab(Vector2(s, 0) if mirror else Vector2.ZERO), 3: {"dir": Vector2(s, -0.3)}}, DT)
		if w.athletes[3].engaged_with < 0:
			return t
	return -1

func _has_event(name: String) -> bool:
	return events.any(func(e): return e[0] == name)

func test_struggle_mirror_and_miss() -> void:
	var b := Athlete.new(0, 0, Athlete.Role.OL, Vector2(40, 24.6))
	var d := Athlete.new(1, 1, Athlete.Role.DL, Vector2(40, 25.5))
	var right := {"dir": Vector2(1, 0)}
	var none := {}
	LinePlay.struggle(b, d, none, none, DT)   # first tick only records the stick
	assert_eq(d.leverage, 0.0, "no juke yet")
	LinePlay.struggle(b, d, none, right, DT)
	assert_true(d.mirror_t > 0.0, "neutral -> side is a juke: window open")
	LinePlay.struggle(b, d, right, right, DT)
	assert_near(d.leverage, T.MIRROR_GAIN, 0.0001, "mirrored: +MIRROR_GAIN")
	LinePlay.struggle(b, d, none, right, DT)
	assert_near(d.leverage, T.MIRROR_GAIN, 0.0001, "holding the same side is no new juke")
	var left := {"dir": Vector2(-1, 0)}
	LinePlay.struggle(b, d, none, left, DT)
	for i in int(ceil(T.MIRROR_WINDOW / DT)) + 1:
		LinePlay.struggle(b, d, right, left, DT)   # blocker on the wrong side
	assert_near(d.leverage, T.MIRROR_GAIN - T.JUKE_GAIN, 0.0001, "window ran out: -JUKE_GAIN")
	LinePlay.struggle(b, d, none, {}, DT)
	LinePlay.struggle(b, d, none, {"dir": Vector2(0.5, -1).normalized()}, DT)
	assert_eq(d.mirror_t, 0.0, "a soft stick (< JUKE_MIN across) is no juke")

func test_new_juke_settles_the_open_window() -> void:
	var b := Athlete.new(0, 0, Athlete.Role.OL, Vector2(40, 24.6))
	var d := Athlete.new(1, 1, Athlete.Role.DL, Vector2(40, 25.5))
	LinePlay.struggle(b, d, {}, {}, DT)
	LinePlay.struggle(b, d, {}, {"dir": Vector2(1, 0)}, DT)
	LinePlay.struggle(b, d, {}, {"dir": Vector2(-1, 0)}, DT)
	assert_near(d.leverage, -T.JUKE_GAIN, 0.0001, "the first juke counts as missed")
	assert_eq(d.mirror_side, LinePlay.Side.LEFT, "the new window wants the left")

func test_mirrored_jukes_pancake_the_rusher() -> void:
	var w := _engaged()
	var d: Athlete = w.athletes[3]
	var ol: Athlete = w.athletes[2]
	var at := _juke_run(w, true, 60)
	assert_true(at >= 0 and _has_event("pancake"), "the bar filled: pancake (tick %d)" % at)
	assert_true(not _has_event("leverage_shed"), "no shed")
	assert_true(d.is_grounded() and absf(d.recover_t - T.PANCAKE_DOWN_MAX) < 0.05, "fast fill: down the longest (%.2f)" % d.recover_t)
	assert_eq(ol.immune_t, 0.0, "the blocker pays no BLOCKER_BEATEN")
	assert_eq(ol.engaged_with, -1, "block over")

func test_unmirrored_jukes_shed_with_a_burst() -> void:
	var w := _engaged()
	var d: Athlete = w.athletes[3]
	var at := _juke_run(w, false, 60)
	assert_true(at >= 0 and _has_event("leverage_shed"), "the bar emptied: shed (tick %d)" % at)
	assert_true(at < roundi(LinePlay.hold(w.block_mode()) / DT), "before the hold ran out")
	assert_true(d.burst_t > 0.0 and d.immune_t > 0.0, "burst and immunity")
	assert_true(w.athletes[2].immune_t > T.BLOCK_IMMUNITY, "blocker beaten")

func test_hold_timeout_is_a_neutral_release() -> void:
	var w := _engaged()
	var d: Athlete = w.athletes[3]
	for i in roundi(LinePlay.hold(w.block_mode()) / DT) + 2:
		w.step({2: _grab(Vector2.ZERO)}, DT)
	assert_eq(d.engaged_with, -1, "released at the hold (ANCHOR on a pass call)")
	assert_true(_has_event("shed") and not _has_event("pancake") and not _has_event("leverage_shed"), "neutral release")
	assert_eq(d.leverage, 0.0, "nobody moved the bar")
	assert_eq(d.burst_t, 0.0, "no burst on a timeout")

func test_spin_and_dash_still_shed() -> void:
	for spin in [true, false]:
		var w := _engaged()
		var d: Athlete = w.athletes[3]
		assert_true(w.evade(d.id, spin, Vector2(1, 0)), "move starts")
		assert_eq(d.engaged_with, -1, "%s sheds" % ("spin" if spin else "dash"))
		assert_eq(d.move_charge, 1.0, "at one charge")

## #531: the ease runs from PANCAKE_FAST_FILL to the mode's own hold, not a fixed 1.5 s.
func test_pancake_down_scales_with_fill_speed() -> void:
	var D := LinePlay.Mode.DRIVE
	var A := LinePlay.Mode.ANCHOR
	for mode in [D, A]:
		assert_near(LinePlay.pancake_down(0.2, mode), T.PANCAKE_DOWN_MAX, 0.0001, "fast fill: max (mode %d)" % mode)
		assert_true(LinePlay.pancake_down(0.8, mode) < LinePlay.pancake_down(0.6, mode), "slower fill, shorter down (mode %d)" % mode)
	assert_near(LinePlay.pancake_down(T.DRIVE_HOLD, D), T.PANCAKE_DOWN_MIN, 0.0001, "run block, whole DRIVE_HOLD: min")
	assert_true(LinePlay.pancake_down(1.6, A) > T.PANCAKE_DOWN_MIN + 0.1, "pass block at 1.6 s: still above min (%.2f)" % LinePlay.pancake_down(1.6, A))
	assert_near(LinePlay.pancake_down(T.ANCHOR_HOLD, A), T.PANCAKE_DOWN_MIN, 0.0001, "pass block, whole ANCHOR_HOLD: min")

## World passes the block mode through: a run-call pancake on the hold's last tick is down about the minimum.
func test_late_run_block_pancake_is_down_the_least() -> void:
	var w := _engaged(RUN)
	var d: Athlete = w.athletes[3]
	d.engage_t = T.DRIVE_HOLD - 2.0 * DT
	d.leverage = 0.999   # DRIVE_BAR_BIAS tips it over this tick
	w.step({2: _grab(Vector2.ZERO)}, DT)
	assert_true(_has_event("pancake") and d.is_grounded(), "pancake on the last tick of the hold")
	assert_near(d.recover_t, T.PANCAKE_DOWN_MIN, 0.06, "down about PANCAKE_DOWN_MIN (%.2f)" % d.recover_t)

func test_leverage_rides_the_snapshot() -> void:
	for v in [-1.0, -0.3, 0.0, 0.4, 1.0]:
		assert_near(LinePlay.dequantize_leverage(LinePlay.quantize_leverage(v)), v, 1.0 / LinePlay.LEVERAGE_STEPS, "%.2f quantizes" % v)
	assert_eq(LinePlay.dequantize_leverage(LinePlay.quantize_leverage(0.0)), 0.0, "0 exact")
	var w := _engaged()
	w.athletes[3].leverage = 0.4
	w.athletes[3].burst_t = T.SHED_BURST_TIME
	w.athletes[3].last_read = O.SLIP
	var m := preload("res://src/sim/match.gd").new(w)
	var copy := Athlete.new(3, 1, Athlete.Role.DL)
	P.apply_athlete_state(copy, bytes_to_var(var_to_bytes(P.encode_snapshot(m, 1))), 3)
	assert_near(copy.leverage, 0.4, 0.0001, "leverage round-trips")
	assert_eq(copy.last_read, O.SLIP, "read bits untouched")
	assert_true(copy.burst_t > 0.45, "burst bits untouched")
	assert_eq(copy.engaged_with, 2, "partner bits untouched")

# ---- #520 run (DRIVE) vs pass (ANCHOR) block modes ----

func test_block_mode_from_the_play_call() -> void:
	var D := LinePlay.Mode.DRIVE
	var A := LinePlay.Mode.ANCHOR
	assert_eq(_pair_world().block_mode(), A, "pass call: ANCHOR")
	assert_eq(_pair_world(RUN).block_mode(), D, "run call: DRIVE")
	assert_eq(_pair_world("Outside Sweep").block_mode(), D, "every run call drives")
	var w := _pair_world(RUN)
	w.kick_play = "punt"
	assert_eq(w.block_mode(), A, "kick: ANCHOR")
	w = _pair_world(RUN)
	w.ball.hold(3)   # the defense has the ball: a return
	assert_eq(w.block_mode(), A, "return: ANCHOR")
	w = _pair_world(RUN)
	w.set_ruleset("chaosball")
	assert_eq(w.block_mode(), A, "Chaosball: ANCHOR")

func test_mode_table() -> void:
	var D := LinePlay.Mode.DRIVE
	var A := LinePlay.Mode.ANCHOR
	assert_eq([LinePlay.hold(D), LinePlay.hold(A)], [1.2, 1.8], "hold: DRIVE 1.2 s, ANCHOR 1.8 s")
	assert_eq([LinePlay.drive(D), LinePlay.drive(A)], [0.8, T.BLOCK_DRIVE], "drive: 0.8 on a run block")
	assert_eq([LinePlay.bar_bias(D), LinePlay.bar_bias(A)], [0.15, 0.0], "bar bias: +0.15/s DRIVE, none ANCHOR")
	var b := Athlete.new(0, 0, Athlete.Role.OL, Vector2(40, 24.6))
	var d := Athlete.new(1, 1, Athlete.Role.DL, Vector2(40, 25.5))
	var rush := {"dir": Vector2(0, -1)}
	assert_near(LinePlay.slide(b, d, {}, D, 1.0).y, 0.6, 0.0001, "DRIVE: rusher driven back 0.6 yd/s")
	assert_near(LinePlay.slide(b, d, rush, D, 1.0).y, 0.6, 0.0001, "DRIVE: even when he pushes")
	assert_near(LinePlay.slide(b, d, rush, A, 1.0).y, -0.3, 0.0001, "ANCHOR: blocker gives ground 0.3 yd/s")
	assert_eq(LinePlay.slide(b, d, {}, A, 1.0), Vector2.ZERO, "ANCHOR: no ground to a rusher who isn't pushing")
	assert_eq(LinePlay.slide(b, d, {"dir": Vector2(1, 0)}, A, 1.0), Vector2.ZERO, "ANCHOR: nor to one working sideways")

func test_hold_follows_the_mode() -> void:
	for play in [RUN, "Verticals"]:
		var w := _engaged(play)
		var hold := LinePlay.hold(w.block_mode())
		var released := -1.0
		for i in roundi(2.0 / DT):
			w.step({2: _grab(Vector2.ZERO)}, DT)
			if w.athletes[3].engaged_with < 0:
				released = (i + 1) * DT
				break
		assert_near(released, hold, 2.5 * DT, "%s releases at %.1f s (got %.2f)" % [play, hold, released])

func test_drive_pushes_the_rusher_back_and_anchor_gives_ground() -> void:
	var moved := {}
	for key in [[RUN, false], ["Verticals", false], ["Verticals", true]]:
		var w := _engaged(key[0])
		var y0: float = w.athletes[3].position.y
		var b0: float = w.athletes[2].position.y
		var d_in := {"dir": Vector2(0, -1)} if key[1] else {}
		for i in 30:
			w.step({2: _grab(Vector2.ZERO), 3: d_in}, DT)
		assert_eq(w.athletes[3].engaged_with, 2, "%s: still engaged" % str(key))
		moved[key] = w.athletes[2].position.y - b0
		assert_near(w.athletes[3].position.y - y0, moved[key], 0.06, "%s: the pair moves together" % str(key))
	assert_near(moved[[RUN, false]], 0.3, 0.05, "DRIVE: rusher driven back ~0.6 yd/s (%.2f in 0.5 s)" % moved[[RUN, false]])
	assert_near(moved[["Verticals", false]], 0.0, 0.01, "ANCHOR: a rusher who doesn't push doesn't move him")
	assert_true(moved[["Verticals", true]] <= -0.14, "ANCHOR: blocker gives ground to a rush (%.2f in 0.5 s)" % moved[["Verticals", true]])

func test_drive_takes_more_of_the_rushers_step() -> void:
	# A rusher pushing across a set blocker (one steady side, so one juke at most) keeps 20% of
	# his step on a run block and 30% on a pass block; the slide runs along the axis, not across it.
	var across := {}
	for play in [RUN, "Verticals"]:
		var w := _engaged(play)
		var x0: float = w.athletes[3].position.x
		for i in 15:
			w.step({2: _grab(Vector2.ZERO), 3: {"dir": Vector2(1, 0)}}, DT)
		across[play] = w.athletes[3].position.x - x0
	assert_true(across[RUN] > 0.0 and across[RUN] < across["Verticals"] * 0.85,
		"DRIVE holds him tighter: %.3f vs %.3f yd" % [across[RUN], across["Verticals"]])

func test_chop_only_on_a_run_call() -> void:
	var run := _contact({"low": true}, {"dir": Vector2(0, -1)}, false, RUN)
	assert_eq(_read_event().get("outcome"), O.CHOP, "DRIVE: LOW chops")
	assert_true(run.athletes[3].is_grounded(), "rusher down")
	var pass_ := _contact({"low": true}, {"dir": Vector2(0, -1)})
	assert_eq(_read_event().get("outcome"), O.TIE, "ANCHOR: LOW reads as MID")
	assert_eq(pass_.athletes[3].engaged_with, 2, "a tie grabs instead")

func test_drive_drifts_the_bar_toward_the_pancake() -> void:
	for play in [RUN, "Verticals"]:
		var w := _engaged(play)
		for i in 60:
			w.step({2: _grab(Vector2.ZERO)}, DT)
		var want := T.DRIVE_BAR_BIAS if play == RUN else 0.0
		assert_near(w.athletes[3].leverage, want, 0.01, "%s: bar after 1 s with no jukes" % play)
