extends "res://tests/test_case.gd"
## #190: the bots' 2-point chart (src/sim/two_point_chart.gd). A table test of every chart
## row and its edges, then whole host ticks in main.gd's order (clocks, bot huddle, bot
## presnap, step): a bot offense that scores late to trail by 2 lines up for two and snaps
## a scrimmage play; early, or with a human on offense, it stays on the PAT kick.
## main.gd calls Match.huddle (where the chart is applied) only while the offense is bot-run.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const AI := preload("res://src/sim/ai.gd")
const T := preload("res://src/sim/tuning.gd")
const Chart := preload("res://src/sim/two_point_chart.gd")
const DT := 1.0 / 60.0
const R := Athlete.Role

func test_chart_rows() -> void:
	# [margin after the TD, seconds left in the quarter, quarter, expected points]
	var rows := [
		[-2, 40.0, 4, 2], [-5, 40.0, 4, 2], [-10, 40.0, 4, 2],   # trailing: tie, FG to tie, TD + 2 to tie
		[1, 40.0, 4, 2], [4, 40.0, 4, 2], [5, 40.0, 4, 2],       # leading: grow it to 3, 6, 7
		[-1, 40.0, 4, 1], [0, 40.0, 4, 1], [-3, 40.0, 4, 1], [-8, 40.0, 4, 1],
		[2, 40.0, 4, 1], [3, 40.0, 4, 1], [6, 40.0, 4, 1], [7, 40.0, 4, 1],
		[-2, 0.0, 4, 2],                                          # TD on the final play: still go
		[-2, Chart.LATE_SECONDS, 4, 2], [-2, Chart.LATE_SECONDS + 1.0, 4, 1],   # long quarters: only the end is late
		[-2, 40.0, 1, 1], [-2, 40.0, 2, 1], [-2, 40.0, 3, 1], [5, 10.0, 3, 1],  # not late: kick
		[-2, 40.0, 5, 1],                                         # overtime never has a try
	]
	for r in rows:
		assert_eq(Chart.points(r[0], r[1], r[2]), r[3], "margin %d, %.0f s left, Q%d" % [r[0], r[1], r[2]])

## A 7v7 match where team 0 scores a touchdown; `before` is the score going in.
## Returns the match at the try's first presnap tick.
func _touchdown(before: Array, quarter: int, left: float) -> Match:
	var w := World.new()
	var cx := w.field.width / 2.0
	var pairs := [[R.C, 0.0, R.DL, -1.5], [R.QB, 0.0, R.LB, 0.0], [R.WR, -18.0, R.CB, -18.0], [R.WR, 18.0, R.CB, 18.0], [R.RB, 4.0, R.S, -8.0], [R.OL, -2.5, R.DL, 1.5], [R.OL, 2.5, R.S, 8.0]]
	for t in 2:
		for p in pairs:
			w.add_two_way(t, p[0], cx + p[1], p[2], cx + p[3])
	var m := Match.new(w)
	m.start(0, 95.0)
	m.clock.quarter = quarter
	m.clock.remaining = left
	m.score = before.duplicate()
	w.snap()
	for i in 30:
		w.step({}, DT)
	w.carrier().position = Vector2(cx, w.field.length + 1.0)
	w.step({}, DT)
	w.step({}, DT)
	m.next_play()
	assert_eq(m.state, Match.State.TRY, "touchdown -> try")
	assert_eq(w.kick_play, "fg", "the PAT kick is lined up first")
	return m

## Host ticks in main.gd's order until the snap; returns the try call the ball was snapped on.
func _run_try(m: Match, humans: Array) -> Dictionary:
	var w := m.world
	var ai := AI.new()
	ai.snaps_on_clock = true
	for i in int(30.0 / DT):
		if w.phase != World.Phase.PRESNAP:
			break
		m.tick(DT, func(): return ai.snap(w) if AI.offense_is_bot(w, humans) else w.snap())
		if AI.offense_is_bot(w, humans):
			m.huddle(AI.huddle_seconds(w, T.HUDDLE_SECONDS))
		ai.presnap_tick(w, humans, DT, m.downs.down, m.downs.distance(), T.HUDDLE_SECONDS)
		w.step(ai.think(w, humans), DT)
	assert_eq(w.phase, World.Phase.LIVE, "the try was snapped")
	return {"points": m.try_points, "kick": w.kick_play, "los": m.downs.los}

func test_bot_down_two_late_goes_for_two() -> void:
	var m := _touchdown([0, 8], 4, 40.0)   # 6-8 after the TD, 0:40 left in Q4
	var call := _run_try(m, [])
	assert_eq(call["points"], 2, "a bot down 2 late goes for two")
	assert_eq(call["kick"], "", "a scrimmage play, not the kick")
	assert_eq(call["los"], m.try_los(2), "snapped from the 2-point spot")

func test_bot_kicks_off_the_chart() -> void:
	var early := _touchdown([0, 8], 1, 40.0)   # down 2, but in Q1
	assert_eq(_run_try(early, []), {"points": 1, "kick": "fg", "los": early.try_los(1)}, "early: kick")
	var tie := _touchdown([0, 7], 4, 40.0)     # down 1 late: the PAT ties
	assert_eq(_run_try(tie, [])["points"], 1, "down 1 late: kick")

func test_human_offense_keeps_its_own_call() -> void:
	var m := _touchdown([0, 8], 4, 40.0)
	var qb = m.world.find_role(0, R.QB)
	assert_eq(_run_try(m, [qb.id])["points"], 1, "a human offense is never switched to two")
