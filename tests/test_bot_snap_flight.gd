extends "res://tests/test_case.gd"
## #939: bots play the snap's flight (SNAP_TIME 0.35 s, AI.think's `holder`). Before, nobody held
## the ball, so the DL, the C/OL and the man defenders got no input until the QB caught it, while
## the receivers already ran. Each case snaps the same 7v7 Verticals v Cover 1 twice: with every
## bot's input, and with main's flight (only the offense's WR/RB moving) as the baseline, then
## compares the two at the catch: each DL has met his blocker (main: in his stance, unengaged) and
## the CBs are level with their WRs (0.35 yd apart in depth vs main's 1.15).

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const AI := preload("res://src/sim/ai.gd")
const Steer := preload("res://src/sim/ai_steer.gd")
const DT := Tick.DT
const R := Athlete.Role

## Snap and step bots until the QB catches it. `as_main`: drop every input main gave nobody.
## Returns [world, ai, {id: ticks with input during the flight}, flight ticks].
func _snap(as_main: bool) -> Array:
	var w := World.new()
	Roster.new().build(w)
	Match.new(w).start(0, 25.0)
	w.call_play("Verticals")
	w.call_defense("cover_1")
	assert_true(w.snap(), "snapped")
	var ai := AI.new()
	var got := {}
	var ticks := 0
	while w.snap_in_flight() and ticks < 60:
		var inp := ai.think(w, [])
		for id in inp.keys():
			var a := w.get_athlete(id)
			if as_main and not (a.team == w.offense_team and a.role in [R.WR, R.RB]):
				inp.erase(id)
			else:
				got[id] = got.get(id, 0) + 1
		w.step(inp, DT)
		ticks += 1
	assert_true(w.ball.is_held_by(w.find_role(0, R.QB).id), "the QB caught the snap")
	return [w, ai, got, ticks]

func _of(w, team: int, roles: Array) -> Array:
	return w.athletes.filter(func(a): return a.team == team and a.role in roles)

func test_line_and_coverage_get_input_through_the_flight() -> void:
	var r := _snap(false)
	var w: World = r[0]
	assert_true(r[3] >= roundi(0.3 * Tick.HZ), "the snap flew %d ticks" % r[3])
	for a in _of(w, 1, [R.DL]) + _of(w, 0, [R.C, R.OL]) + _of(w, 1, [R.CB, R.S, R.LB]):
		assert_eq(r[2].get(a.id, 0), r[3], "%s %d gets input on every tick of the flight" % [Athlete.Role.keys()[a.role], a.id])

func test_first_tick_rush_protect_and_cover_play_the_qb() -> void:
	var w := World.new()
	Roster.new().build(w)
	Match.new(w).start(0, 25.0)
	w.call_play("Verticals")
	w.call_defense("cover_1")
	assert_true(w.snap() and w.snap_in_flight(), "the snap is in the air")
	var qb := w.find_role(0, R.QB)
	var inp := AI.new().think(w, [])
	for dl in _of(w, 1, [R.DL]):
		assert_true(inp.has(dl.id) and inp[dl.id]["dir"].dot((qb.position - dl.position).normalized()) > 0.8, "DL %d rushes the QB" % dl.id)
	for ol in _of(w, 0, [R.C, R.OL]):
		assert_true(inp.has(ol.id) and inp[ol.id]["dir"] == Steer.protect(w, ol, qb)["dir"], "%d pass-protects the QB" % ol.id)

func test_at_the_catch_dl_closer_and_man_defenders_level() -> void:
	var fix := _snap(false)
	var old := _snap(true)
	var wf: World = fix[0]
	var wo: World = old[0]
	assert_eq(fix[3], old[3], "same flight")
	var qf := wf.find_role(0, R.QB).position
	var qo := wo.find_role(0, R.QB).position
	var dls := _of(wf, 1, [R.DL])
	assert_true(not dls.is_empty(), "7v7 has a DL")
	for dl in dls:
		var df: float = dl.position.distance_to(qf)
		var d_old: float = wo.get_athlete(dl.id).position.distance_to(qo)
		assert_true(df < d_old - 0.05, "DL %d is closer to the QB at the catch: %.2f vs main's %.2f yd" % [dl.id, df, d_old])
		assert_true(dl.engaged_with >= 0 and wo.get_athlete(dl.id).engaged_with < 0,
			"DL %d already meets his blocker at the catch (main: still in his stance)" % dl.id)
	var man := 0
	for d in _of(wf, 1, [R.CB, R.S, R.LB]):
		var rid: int = fix[1].man_of(d.id)
		if rid < 0:
			continue
		man += 1
		var gf := absf(d.position.y - wf.get_athlete(rid).position.y)
		var go := absf(wo.get_athlete(d.id).position.y - wo.get_athlete(rid).position.y)
		var moved: float = d.position.distance_to(wo.get_athlete(d.id).position)
		assert_true(moved > 0.2, "man defender %d moved with his receiver (%.2f yd off main's spot)" % [d.id, moved])
		assert_true(gf < go - 0.3, "man defender %d is level with receiver %d: %.2f yd apart vs main's %.2f" % [d.id, rid, gf, go])
	assert_true(man >= 2, "Cover 1 has man defenders (%d)" % man)
