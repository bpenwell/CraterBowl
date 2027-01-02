extends "res://tests/test_case.gd"
## Training ground + stations (blocking / catching / practice field / hub portals).

const World := preload("res://src/sim/world.gd")
const Drills := preload("res://src/sim/drills.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const AI := preload("res://src/sim/ai.gd")
const Steer := preload("res://src/sim/ai_steer.gd")
const MatchConfig := preload("res://src/sim/match_config.gd")
const DT := Tick.DT
const R := Athlete.Role
const LinePlay := preload("res://src/sim/line_play.gd")
const BlockingCoach := preload("res://src/sim/blocking_coach.gd")
const BlockingDriver := preload("res://tests/flow/blocking_station_driver.gd")
const Controls := preload("res://src/ui/controls.gd")

func _drill(kind: String) -> Array:
	var w := World.new()
	MatchConfig.apply_field(w.field, 7)
	var d := Drills.new()
	d.build(w, kind)
	w.event.connect(d.on_event)
	d.start_rep(w)
	return [w, d]

## Run one rep with `policy(world, drill) -> input` for the human. Returns true if reset requested.
func _run(w: World, d: Drills, ai: AI, policy: Callable, max_frames: int = 900) -> bool:
	ai.jukes_enabled = false   # as main.gd sets it in drills (#839)
	for i in max_frames:
		var inputs := ai.think(w, [d.me])
		d.override_inputs(w, inputs)
		inputs[d.me] = policy.call(w, d)
		w.step(inputs, DT)
		if d.tick(w, DT):
			return true
	return false

func _idle(_w, _d) -> Dictionary:
	return {"dir": Vector2.ZERO, "sprint": false}

func test_kinds_and_stations() -> void:
	for k in ["hub", "blocking", "catching", "field"]:
		assert_true(Drills.valid(k), k)
		assert_true(Drills.is_training(k), k)
	assert_true(not Drills.is_training("passing"))
	assert_eq(Drills.STATIONS.size(), 3, "three portals")

func test_blocking_build() -> void:
	var r := _drill("blocking")
	var w: World = r[0]
	var d: Drills = r[1]
	assert_eq(w.get_athlete(d.me).role, R.C, "you are the center")
	assert_true(w.find_role(0, R.QB) != null, "bot QB")
	assert_eq(w.phase, World.Phase.PRESNAP)
	assert_true(w.ball.is_held_by(d.me), "center has the ball")
	var active := 0
	for a in w.athletes:
		if a.team == 1 and absf(a.position.y - Drills.LOS) < 2.0:
			active += 1
	assert_eq(active, 1, "level 1: one rusher on the line, the rest benched")

## #970: the blocking card names Grab per device through Controls.fill, and no station card names the mouse on a pad.
func test_drill_cards_name_grab_per_device() -> void:
	var card: String = _drill("blocking")[1].card()[1]
	var keys := Controls.fill(card, {}, false)
	var pad := Controls.fill(card, {}, true)
	assert_true(keys.contains("\nHOLD RIGHT MOUSE, READ HIS MOVE"), "keyboard: right mouse (%s)" % keys)
	assert_true(pad.contains("\nHOLD LT, READ HIS MOVE") and not pad.contains("MOUSE"), "pad: LT, never the mouse (%s)" % pad)
	for kind in ["hub", "blocking", "catching", "field"]:
		var text := Controls.fill(_drill(kind)[1].card()[1], {}, true)
		assert_true(not text.contains("{") and not text.contains("MOUSE"), "%s card on a pad: no raw token or mouse (%s)" % [kind, text])
		assert_true(not text.contains("BACKSPACE"), "%s card on a pad: no Backspace, no pad input is it (#989: %s)" % [kind, text])

## #989: the hub card says how to come back with Backspace on keys and the pause menu (Start) on a pad.
func test_hub_card_names_the_way_back_per_device() -> void:
	var card: String = _drill("hub")[1].card()[1]
	assert_true(Controls.fill(card, {}, false).contains("\nFROM ANY STATION, BACKSPACE BRINGS YOU BACK HERE"), "keys: Backspace (%s)" % Controls.fill(card, {}, false))
	assert_true(Controls.fill(card, {}, true).contains("\nFROM ANY STATION, THE PAUSE MENU (START) BRINGS YOU BACK HERE"), "pad: the pause menu (%s)" % Controls.fill(card, {}, true))

func test_blocking_autosnap_and_sack_when_idle() -> void:
	var r := _drill("blocking")
	var w: World = r[0]
	var d: Drills = r[1]
	var ai := AI.new()
	var bench_pos: Vector2 = w.get_athlete(d._rushers[2]).position
	assert_true(_run(w, d, ai, _idle), "rep ends")
	assert_true(w.phase != World.Phase.PRESNAP, "auto-snapped")
	assert_eq(d.sacks, 1, "an idle center gives up the sack")
	assert_eq(d.successes, 0)
	assert_true(w.get_athlete(d._rushers[2]).position.distance_to(bench_pos) < 0.01, "benched rusher stays put")
	assert_true(not d.banners.is_empty() and d.banners[-1][0] == "SACKED", "sack banner")

func test_blocking_protect_keeps_pocket_clean() -> void:
	var r := _drill("blocking")
	var w: World = r[0]
	var d: Drills = r[1]
	var ai := AI.new()
	var protect := func(wo, dr):
		return Steer.protect(wo, wo.get_athlete(dr.me), wo.get_athlete(dr._qb))
	var clean := 0
	for rep in 3:
		assert_true(_run(w, d, ai, protect), "rep %d ends" % rep)
		clean += 1 if d.last_result == "CLEAN POCKET" else 0
		d.start_rep(w)
	assert_true(clean >= 2, "a good blocker wins level 1 (%d/3 clean)" % clean)
	assert_true(d.blocks_made >= 2, "blocks counted (%d)" % d.blocks_made)

func test_levels_up_and_down() -> void:
	var r := _drill("blocking")
	var d: Drills = r[1]
	for i in 3:
		d.rep_over = false
		d.on_event("pocket_clean", {})
	assert_eq(d.level, 2, "3 clean reps -> level 2")
	assert_eq(d.banners.filter(func(b): return b[0] == "LEVEL 2").size(), 1, "level-up banner")
	d.rep_over = false
	d.on_event("tackle", {})
	assert_eq(d.level, 1, "a sack drops a level")
	assert_eq(d.streak, 0)

func test_blocking_level_lines_up_more() -> void:
	var r := _drill("blocking")
	var w: World = r[0]
	var d: Drills = r[1]
	d.level = 3
	d.start_rep(w)
	var rush := 0
	var block := 0
	for a in w.athletes:
		if absf(a.position.y - Drills.LOS) < 2.0 and a.position.x < w.field.width - 2.0:
			if a.team == 1:
				rush += 1
			elif a.role == R.OL:
				block += 1
	assert_eq(rush, 3, "level 3: three rushers")
	assert_eq(block, 2, "level 3: two bot linemates")

func test_blocking_station_rewards_mirroring_at_every_level() -> void:
	var mirror := func(world, drill): return BlockingDriver.grab(world, drill, true)
	var square := func(world, drill): return BlockingDriver.grab(world, drill, false)
	var idle := func(_world, _drill): return {"dir": Vector2.ZERO, World.HUMAN: true}
	for level in [1, 2, 3]:
		var clean := _clean_pockets(level, mirror)
		var square_clean := _clean_pockets(level, square)
		var idle_clean := _clean_pockets(level, idle)
		assert_true(clean > 6, "level %d: mirroring kept %d/12 pockets clean" % [level, clean])
		assert_true(square_clean < 6, "level %d: square kept %d/12 pockets clean" % [level, square_clean])
		assert_true(idle_clean <= 6, "level %d: idle kept %d/12 pockets clean" % [level, idle_clean])

func _clean_pockets(level: int, policy: Callable) -> int:
	var w := World.new()
	MatchConfig.apply_field(w.field, 7)
	var d := Drills.new()
	d.build(w, "blocking")
	w.event.connect(d.on_event)
	var ai := AI.new()
	var clean := 0
	for rep in 12:
		d.level = level
		d.start_rep(w)
		assert_true(_run(w, d, ai, policy), "level %d rep %d ends" % [level, rep + 1])
		clean += int(d.last_result == "CLEAN POCKET")
	return clean

func test_catching_routes_and_cushion() -> void:
	var r := _drill("catching")
	var w: World = r[0]
	var d: Drills = r[1]
	assert_eq(w.route_of.get(d.me, ""), Drills.CATCH_ROUTES[0], "first route")
	var cb := w.find_role(1, R.CB)
	assert_near(cb.position.y - Drills.LOS, Drills.CB_CUSHION[0], 0.01)
	d.level = 3
	d.start_rep(w)
	assert_eq(w.route_of.get(d.me, ""), Drills.CATCH_ROUTES[1], "route rotates")
	assert_near(cb.position.y - Drills.LOS, Drills.CB_CUSHION[2], 0.01, )
	for i in int(Drills.SNAP_DELAY / DT) + 2:
		d.tick(w, DT)
	assert_eq(w.phase, World.Phase.LIVE, "auto-snap")

func test_catching_race_records_best() -> void:
	var r := _drill("catching")
	var d: Drills = r[1]
	for i in Drills.CATCH_RACE:
		d.rep_over = false
		d.session_t += 4.0
		d.on_event("catch", {"by": d.me})
	assert_eq(d.race_done, 1)
	assert_near(float(d.bests["catch_race_time"]), 60.0, 0.01)
	assert_near(d.session_t, 0.0, 0.001, "race clock resets")
	d.rep_over = false
	d.on_event("interception", {})
	assert_eq(d.last_result, "PICKED OFF")

func test_field_targets_score() -> void:
	var r := _drill("field")
	var w: World = r[0]
	var d: Drills = r[1]
	assert_eq(w.phase, World.Phase.LIVE, "ball live in your hands")
	assert_true(w.ball.is_held_by(d.me))
	var ts := Drills.target_list(w.field)
	d.on_event("throw", {})
	d.on_event("incomplete", {"at": ts[2]["pos"]})
	assert_eq(d.points, 4, "deep bullseye = 3 + 1")
	d.on_event("throw", {})
	d.on_event("incomplete", {"at": ts[0]["pos"] + Vector2(2.5, 0)})
	assert_eq(d.points, 5, "short ring edge = 1")
	d.on_event("throw", {})
	d.on_event("incomplete", {"at": Vector2(1, 1)})
	assert_eq(d.last_result, "MISS")
	assert_eq(d.hits, 2)
	assert_eq(d.throws, 3)

func test_field_real_throw_respawns_ball() -> void:
	var r := _drill("field")
	var w: World = r[0]
	var d: Drills = r[1]
	var t: Vector2 = Drills.target_list(w.field)[0]["pos"]
	var a := w.get_athlete(d.me)
	a.position = t - Vector2(0, 10)
	assert_true(w.throw(d.me, t, 0.6), "throw allowed from anywhere")
	var respawned := false
	for i in 400:
		w.step({}, DT)
		d.tick(w, DT)
		if d.throws == 1 and w.ball.is_held_by(d.me) and w.phase == World.Phase.LIVE:
			respawned = true
			break
	assert_true(respawned, "ball back in your hands")
	assert_true(d.hits == 1, "the real throw hit the short target (%s)" % d.last_result)

func test_dash_timer() -> void:
	var r := _drill("field")
	var w: World = r[0]
	var d: Drills = r[1]
	var lane := Drills.dash_lane(w.field)
	var a := w.get_athlete(d.me)
	a.position = Vector2(lane["x"], lane["start"] - 3.0)
	var frames := 0
	while frames < 1200 and d.dash_last < 0.0:
		w.step({d.me: {"dir": Vector2(0, 1), "sprint": true}}, DT)
		d.tick(w, DT)
		frames += 1
	assert_true(d.dash_last > 3.0 and d.dash_last < 8.0, "40 yd time %.2f" % d.dash_last)
	assert_near(float(d.bests["dash_40"]), d.dash_last, 0.001)
	# Leaving the lane cancels a run.
	a.position = Vector2(lane["x"], lane["start"] - 1.0)
	d._prev = a.position
	for i in 30:
		w.step({d.me: {"dir": Vector2(0, 1), "sprint": true}}, DT)
		d.tick(w, DT)
	assert_true(d.dash_t >= 0.0, "running")
	a.position.x -= 10.0
	d.tick(w, DT)
	assert_true(d.dash_t < 0.0, "left the lane: cancelled")

func test_hub_portals() -> void:
	var r := _drill("hub")
	var w: World = r[0]
	var d: Drills = r[1]
	assert_eq(w.athletes.size(), 1)
	assert_eq(w.phase, World.Phase.LIVE, "free roam")
	d.tick(w, DT)
	assert_eq(d.portal, "", "spawn is clear of portals")
	var ps := Drills.portal_positions(w.field)
	for i in ps.size():
		w.get_athlete(d.me).position = ps[i]
		d.portal = ""
		d.tick(w, DT)
		assert_eq(d.portal, Drills.STATIONS[i], "portal %d" % i)

func test_station_exit_portal() -> void:
	var r := _drill("field")
	var w: World = r[0]
	var d: Drills = r[1]
	w.get_athlete(d.me).position = Drills.EXIT_PORTAL
	d.tick(w, DT)
	assert_eq(d.portal, "hub", "exit portal returns to the training ground")

func test_bests_persist() -> void:
	var path := "user://test_training_bests.json"
	var d := Drills.new()
	d.load_bests(path)
	d.bests = {}
	d.bests["dash_40"] = 4.5
	d.save_bests()
	var d2 := Drills.new()
	d2.load_bests(path)
	assert_near(float(d2.bests["dash_40"]), 4.5, 0.001)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

# ---- #523: the blocking station drills Line Play 2.0 reads and mirrors ----

## You hold Grab (a human block) and protect the QB like the bot does. Near contact you take
## `contact_side` (+1 your right, -1 your left, 0 straight); engaged, you mirror his jukes
## when `mirror`, else stand square.
func _grabber(contact_side: float, mirror: bool) -> Callable:
	return func(wo, dr):
		var a = wo.get_athlete(dr.me)
		var r = wo.get_athlete(dr._rushers[0])
		var inp: Dictionary = Steer.protect(wo, a, wo.get_athlete(dr._qb))
		inp["block"] = true
		inp[World.HUMAN] = true
		var axis: Vector2 = (r.position - a.position).normalized()
		var right := Vector2(axis.y, -axis.x)
		if a.engaged_with == r.id:
			inp["dir"] = right * dr.coach.juke_sign(wo) if mirror else Vector2.ZERO
		elif a.position.distance_to(r.position) <= BlockingCoach.RUSH_READ_RANGE + 0.5:
			inp["dir"] = (axis * 0.6 + right * 0.8 * contact_side).normalized()
		return inp

func _blocking_rep(level: int, move: String, policy: Callable) -> Array:
	var r := _drill("blocking")
	var w: World = r[0]
	var d: Drills = r[1]
	d.level = level
	d.start_rep(w)   # re-place for the level
	d.coach.rush_move = move
	var events := []
	w.event.connect(func(n, data): events.append([n, data]))
	_run(w, d, AI.new(), policy)
	return [w, d, events]

## Your reads (you as the blocker) from a `_blocking_rep` result; the bot linemate's are left out.
func _reads(rep: Array) -> Array:
	var me: int = rep[1].me
	return rep[2].filter(func(e): return e[0] == "read" and e[1]["blocker"] == me).map(func(e): return e[1]["outcome"])

func test_blocking_rush_moves_by_level() -> void:
	assert_eq(BlockingCoach.RUSH_MOVES[0], ["bull"], "level 1: he only bulls")
	assert_true("rip_l" in BlockingCoach.RUSH_MOVES[1] and "rip_r" in BlockingCoach.RUSH_MOVES[1], "level 2 adds rips")
	assert_true("dip" in BlockingCoach.RUSH_MOVES[2], "level 3 adds the dip")
	var r := _drill("blocking")
	var d: Drills = r[1]
	d.level = 3
	var seen := {}
	for i in 8:
		d.start_rep(r[0])
		seen[d.coach.rush_move] = true
	assert_eq(seen.size(), 4, "every level-3 move comes up within 8 reps (%s)" % [seen.keys()])

func test_blocking_read_beaten_by_a_rip_then_mirrored() -> void:
	var r := _blocking_rep(2, "rip_r", _grabber(0.0, false))
	var d: Drills = r[1]
	var reads := _reads(r)
	assert_true(not reads.is_empty() and reads[0] == LinePlay.Outcome.SLIP, "square vs a rip: beaten (%s)" % [reads])
	assert_eq(d.coach.rep_read, "BEAT", "the rep remembers the read")
	assert_true(d.coach.tip.begins_with("BEAT") and "RIPPED TO YOUR RIGHT" in d.coach.tip and "MIRROR HIS SIDE" in d.coach.tip, "coach line: %s" % d.coach.tip)
	assert_eq(d.coach.read_record()["lost"], reads.filter(func(o): return o == LinePlay.Outcome.SLIP).size(), "counted as lost")
	r = _blocking_rep(2, "rip_r", _grabber(1.0, false))
	reads = _reads(r)
	assert_true(not reads.is_empty() and reads[0] == LinePlay.Outcome.TIE, "matching his side ties (%s)" % [reads])
	assert_true("READ TIE" in r[1].banners[-1][1], "the result banner shows the read: %s" % [r[1].banners[-1]])

## The station is pass pro (#520 ANCHOR: the QB holds the ball, no run call), so Low reads as
## MID and there is no chop here: it ties a bull. A dip still beats a MID grab.
func test_blocking_pass_pro_no_chop_and_dip() -> void:
	var low := func(wo, dr):
		var inp: Dictionary = _grabber(0.0, false).call(wo, dr)
		inp["low"] = true
		return inp
	var r := _blocking_rep(2, "bull", low)
	assert_eq(r[0].block_mode(), LinePlay.Mode.ANCHOR, "the station blocks in pass pro")
	var reads := _reads(r)
	assert_true(not reads.is_empty() and reads[0] == LinePlay.Outcome.TIE and not reads.has(LinePlay.Outcome.CHOP), "Low into a bull in pass pro: a tie, no chop (%s)" % [reads])
	r = _blocking_rep(3, "dip", _grabber(0.0, false))
	reads = _reads(r)
	assert_true(not reads.is_empty() and reads[0] == LinePlay.Outcome.SLIP, "a MID grab vs a dip is beaten (%s)" % [reads])
	assert_true("JUMP" in r[1].coach.tip, "coach says jump: %s" % r[1].coach.tip)

func test_blocking_mirrors_fill_the_bar() -> void:
	var r := _blocking_rep(3, "bull", _grabber(0.0, true))
	var d: Drills = r[1]
	var names: Array = r[2].map(func(e): return e[0])
	assert_true(names.has("pancake"), "mirroring every juke pancakes him (%s)" % [names.filter(func(n): return n in ["read", "pancake", "leverage_shed", "shed"])])
	assert_eq(d.coach.pancakes, 1, "pancake counted")
	assert_true(d.coach.mirrors >= 3 and d.coach.mirrors == d.coach.jukes, "every juke mirrored (%d/%d)" % [d.coach.mirrors, d.coach.jukes])
	assert_true(d.banners.any(func(b): return b[0] == "PANCAKE"), "pancake banner")

func test_blocking_unmatched_jukes_shed() -> void:
	var r := _blocking_rep(3, "bull", _grabber(0.0, false))
	var d: Drills = r[1]
	assert_true(d.coach.sheds >= 1, "level-3 jukes empty the bar on a square blocker (sheds %d)" % d.coach.sheds)
	assert_true(d.coach.jukes >= 4 and d.coach.mirrors == 0, "jukes counted, none mirrored (%d/%d)" % [d.coach.mirrors, d.coach.jukes])
	assert_true(d.banners.any(func(b): return b[0] == "SHED"), "shed banner")
	assert_true("MIRRORED 0/" in d.card()[1], "the card keeps the session record: %s" % d.card()[1])
