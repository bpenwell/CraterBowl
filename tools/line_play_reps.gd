extends SceneTree
## Dev tool (#523): scripted Line Play 2.0 reps for tuning, recorded in docs/features/line-play.md
## "Playtest numbers". No humans needed: the "blocker" mirrors the rusher's jukes after a fixed
## delay, standing in for reaction time + network latency.
## godot --headless --path . -s res://tools/line_play_reps.gd
## Prints:
##   1. the read table's outcome mix when both sides pick height and side at random (81 combos)
##   2. a mirror-delay sweep: an engaged tie, the rusher jukes every J s, the blocker follows each
##      juke D ms later; mirror rate, how the block ended, and when
##   3. fixed blocker strategies (stand square, hold one side) vs the same jukes
##   4. the blocking station (src/sim/drills.gd) per level with a square blocker and delayed mirrors
const Tick := preload("res://src/sim/tick.gd")

const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const Drills := preload("res://src/sim/drills.gd")
const AI := preload("res://src/sim/ai.gd")
const Steer := preload("res://src/sim/ai_steer.gd")
const MatchConfig := preload("res://src/sim/match_config.gd")
const T := preload("res://src/sim/tuning.gd")
const DT := Tick.DT

func _initialize() -> void:
	_read_mix()
	_delay_sweep()
	_strategies()
	_station()
	quit(0)

func _read_mix() -> void:
	var names := ["NONE", "WIN", "TIE", "CHOP", "FLIP", "HURDLE", "SLIP"]
	for mode in [LinePlay.Mode.DRIVE, LinePlay.Mode.ANCHOR]:
		var counts := {}
		for bh in 3:
			for bs in 3:
				for rh in 3:
					for rs in 3:
						var o := LinePlay.read(bh, bs, rh, rs, mode)
						counts[names[o]] = counts.get(names[o], 0) + 1
		print("READ MIX %s (81 combos): %s" % ["DRIVE" if mode == LinePlay.Mode.DRIVE else "ANCHOR", counts])
	# A blocker who always plays MID / middle against a random rusher.
	var counts := {}
	for rh in 3:
		for rs in 3:
			var o := LinePlay.read(LinePlay.Height.MID, LinePlay.Side.MIDDLE, rh, rs)
			counts[names[o]] = counts.get(names[o], 0) + 1
	print("READ MIX blocker MID/MIDDLE vs random rusher (9 combos): %s" % counts)

## An engaged tie, same pair as tests/test_line_play.gd.
func _pair() -> World:
	var w := World.new()
	w.add_athlete(0, Athlete.Role.C, Vector2(26, 20))
	w.add_athlete(0, Athlete.Role.QB, Vector2(26, 15))
	w.add_athlete(0, Athlete.Role.OL, Vector2(40, 24.6))
	w.add_athlete(1, Athlete.Role.DL, Vector2(40, 25.5))
	w.setup_formation(25.0)
	w.athletes[2].position = Vector2(40, 24.6)
	w.athletes[3].position = Vector2(40, 25.5)
	w.snap()
	w.athletes[2].facing = Vector2(0, 1)
	w.step({2: {"dir": Vector2.ZERO, "block": true, World.HUMAN: true}}, DT)
	return w

## One engagement: the rusher flips sides every `juke_s`; `blocker_at.call(t, side_history)`
## gives the blocker's stick x. Returns {end, t, mirrors, jukes}.
func _rep(juke_s: float, blocker_at: Callable) -> Dictionary:
	var w := _pair()
	var d: Athlete = w.athletes[3]
	var hist := []
	var ev := []
	w.event.connect(func(n, _x): ev.append(n))
	var mirrors := 0
	var jukes := 0
	var n := maxi(1, roundi(juke_s / DT))
	for t in 200:
		var s := 1.0 if (t / n) % 2 == 0 else -1.0
		hist.append(s)
		var before := d.leverage
		w.step({2: {"dir": Vector2(blocker_at.call(t, hist), 0), "block": true, World.HUMAN: true},
			3: {"dir": Vector2(s, -0.3)}}, DT)
		var dv := d.leverage - before
		if dv >= T.MIRROR_GAIN * 0.6 or (dv > 0.0 and d.leverage >= 1.0):
			mirrors += 1
			jukes += 1
		elif dv <= -T.JUKE_GAIN * 0.6 or (dv < 0.0 and d.leverage <= -1.0):
			jukes += 1
		if d.engaged_with < 0:
			var end := "pancake" if ev.has("pancake") else ("shed" if ev.has("leverage_shed") else "timeout")
			return {"end": end, "t": (t + 1) * DT, "mirrors": mirrors, "jukes": jukes, "lev": d.leverage}
	return {"end": "?", "t": 200 * DT, "mirrors": mirrors, "jukes": jukes, "lev": d.leverage}

func _delay_sweep() -> void:
	print("MIRROR DELAY SWEEP (MIRROR_WINDOW %.2f s, MIRROR_GAIN %.2f, JUKE_GAIN %.2f, pass call: ANCHOR_HOLD %.1f s)" % [T.MIRROR_WINDOW, T.MIRROR_GAIN, T.JUKE_GAIN, T.ANCHOR_HOLD])
	for juke_s in [0.3, 0.4, 0.5]:
		for delay_ms in [0, 50, 100, 150, 200, 250, 300, 400]:
			var k := roundi(delay_ms / 1000.0 / DT)
			var r := _rep(juke_s, func(t, h): return h[t - k] if t - k >= 0 else 0.0)
			print("  juke every %.2f s, mirror after %3d ms: %-8s at %.2f s, mirrored %d/%d, bar %+.2f" % [juke_s, delay_ms, r["end"], r["t"], r["mirrors"], r["jukes"], r["lev"]])

func _strategies() -> void:
	print("FIXED BLOCKER STRATEGIES")
	for juke_s in [0.3, 0.5]:
		var square := _rep(juke_s, func(_t, _h): return 0.0)
		var lean := _rep(juke_s, func(_t, _h): return 1.0)
		var guess := _rep(juke_s, func(t, _h): return 1.0 if (t / 15) % 2 == 0 else -1.0)
		print("  juke every %.2f s: square %s %.2f s %d/%d | hold right %s %.2f s %d/%d | own 0.25 s rhythm %s %.2f s %d/%d" % [juke_s,
			square["end"], square["t"], square["mirrors"], square["jukes"], lean["end"], lean["t"], lean["mirrors"], lean["jukes"],
			guess["end"], guess["t"], guess["mirrors"], guess["jukes"]])

func _station() -> void:
	print("BLOCKING STATION (blocking_coach.gd scripted rusher), 12 reps per row")
	for level in [1, 2, 3]:
		for delay_ms in [-1, 0, 100, 200]:
			var w := World.new()
			MatchConfig.apply_field(w.field, 7)
			var d := Drills.new()
			d.build(w, "blocking")
			w.event.connect(d.on_event)
			var ai := AI.new()
			ai.jukes_enabled = false   # as main.gd sets it in drills (#839)
			var k := roundi(maxf(0, delay_ms) / 1000.0 / DT)
			var hist := []
			var clean := 0
			for rep in 12:
				d.level = level
				d.start_rep(w)
				hist.clear()
				for i in 900:
					var inputs := ai.think(w, [d.me])
					d.override_inputs(w, inputs)
					var a = w.get_athlete(d.me)
					var rr = w.get_athlete(d._rushers[0])
					var inp: Dictionary = Steer.protect(w, a, w.get_athlete(d._qb))
					inp["block"] = true
					inp[World.HUMAN] = true
					hist.append(d.coach.juke_sign(w))
					if a.engaged_with == rr.id and delay_ms >= 0:
						var axis: Vector2 = (rr.position - a.position).normalized()
						var s: float = hist[hist.size() - 1 - k] if hist.size() > k else 0.0
						inp["dir"] = Vector2(axis.y, -axis.x) * s
					elif a.engaged_with == rr.id:
						inp["dir"] = Vector2.ZERO
					inputs[d.me] = inp
					w.step(inputs, DT)
					if d.tick(w, DT):
						break
				clean += 1 if d.last_result == "CLEAN POCKET" else 0
			var rec := d.coach.read_record()
			print("  level %d, %s: clean %d/12, reads W%d T%d L%d, mirrored %d/%d, pancakes %d, sheds %d" % [level,
				"square blocker" if delay_ms < 0 else "mirror after %d ms" % delay_ms, clean, rec["won"], rec["tied"], rec["lost"],
				rec["mirrors"], rec["jukes"], rec["pancakes"], rec["sheds"]])
