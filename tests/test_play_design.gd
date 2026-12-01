extends "res://tests/test_case.gd"
## #555 play design: the run's carrier (the RB or a WR: an end around), a handoff called to a
## side, the option (a bot QB keeps or pitches on his read; a pitch from past the line; a pitch
## man who stays behind the QB), pre-snap motion with a snap cue (Space starts it, the cue snaps,
## a second Space snaps early), the editor's clicks (play_paths.gd), the diagram and the wire.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const AI := preload("res://src/sim/ai.gd")
const Playbook := preload("res://src/sim/playbook.gd")
const PlayPaths := preload("res://src/ui/play_paths.gd")
const Motion := preload("res://src/sim/motion.gd")
const PlayDiagram := preload("res://src/ui/play_diagram.gd")
const Protocol := preload("res://src/net/protocol.gd")
const T := preload("res://src/sim/tuning.gd")
const R := Athlete.Role
const DT := 1.0 / 60.0

func _match(size: int = 7) -> Match:
	var world := World.new()
	Roster.new().build(world, size)
	var m := Match.new(world)
	m.start(0, 30.0)
	return m

## WR L motions 10 yd across, the ball is snapped at `cue` of it.
func _motion_pass(cue := 0.5) -> Dictionary:
	return {"name": "Motion Go", "kind": "pass", "formation": 0, "routes": {1: "GO", 2: "SLANT", 3: "FLAT"},
		"motion": {"slot": 1, "path": PackedVector2Array([Vector2(10, 0)]), "snap": cue}}

## A jet sweep: WR L motions across behind the line and takes the handoff on the QB's left.
func _jet_sweep() -> Dictionary:
	return {"name": "Jet", "kind": "run", "formation": 0, "exchange": "handoff", "carrier": 1, "side": "left",
		"run": PackedVector2Array([Vector2(6, -1), Vector2(14, 2), Vector2(14, 14)]),
		"motion": {"slot": 1, "path": PackedVector2Array([Vector2(8, -1), Vector2(16, -1)]), "snap": 0.75}}

func _option() -> Dictionary:
	return {"name": "Speed Option", "kind": "run", "formation": 0, "exchange": "option",
		"run": PackedVector2Array([Vector2(8, -3), Vector2(14, 0), Vector2(14, 14)])}

func test_sanitize_new_fields() -> void:
	var p := Playbook.sanitize_play(_jet_sweep(), "offense")
	assert_eq([p.carrier, p.side, p.exchange], [1, "left", "handoff"])
	assert_eq(p.motion, {"slot": 1, "path": PackedVector2Array([Vector2(8, -1), Vector2(16, -1)]), "snap": 0.75})
	var bad := Playbook.sanitize_play({"name": "x", "kind": "run", "run": [Vector2(1, 1)], "carrier": 5, "side": "up",
		"exchange": "option", "motion": {"slot": 2, "path": [Vector2(3, 4)], "snap": NAN}}, "offense")
	assert_eq(bad.carrier, Playbook.RB_SLOT, "the carrier is a receiver slot, else the RB")
	assert_true(not bad.has("side"), "unknown sides are dropped")
	assert_eq(bad.exchange, "option")
	assert_eq(bad.motion.path[0], Vector2(3, 0), "motion never moves toward the line")
	assert_eq(bad.motion.snap, 1.0, "a non-finite cue snaps when the motion ends")
	for m in [{"slot": 0, "path": [Vector2(1, 0)]}, {"slot": 1, "path": []}, {"slot": 1}, "x"]:
		assert_true(not Playbook.sanitize_play({"name": "x", "kind": "pass", "motion": m}, "offense").has("motion"), "drops %s" % str(m))
	assert_eq(Playbook.sanitize_play({"name": "x", "kind": "pass", "motion": {"slot": 3, "path": [Vector2(1, 0)], "snap": 0.0}},
		"offense").motion.snap, 0.25, "the cue is at least a quarter of the motion")

func test_motion_starts_on_the_snap_and_the_cue_snaps() -> void:
	var w := _match().world
	var wr := w.athlete_at_slot(0, 1)
	var events := []
	w.event.connect(func(n, _d): events.append(n))
	assert_true(w.call_custom_play(_motion_pass(0.5)))
	var from := wr.position
	assert_true(w.snap(), "Space on a motion play is accepted")
	assert_eq(w.phase, World.Phase.PRESNAP, "...and sends him in motion instead of snapping")
	assert_true(events.has("motion") and w.motion_t >= 0.0)
	assert_true(not w.call_play("Mesh") and not w.call_custom_play(_motion_pass()) and not w.flip_play(), "no audible once he moves")
	var steps := 0
	while w.phase == World.Phase.PRESNAP and steps < 300:
		w.step({}, DT)
		steps += 1
	var want := 0.5 * 10.0 / T.MOTION_SPEED
	assert_near(steps * DT, want, 2.0 * DT, "the cue snaps halfway through the motion (%.2f s)" % (steps * DT))
	assert_eq(w.phase, World.Phase.LIVE)
	assert_near(wr.position.x - from.x, 5.0, 0.3, "he's halfway across at the snap")
	assert_near(wr.position.y, from.y, 0.05, "motion along the line, never toward it")
	assert_true(wr.velocity.x > T.MOTION_SPEED * 0.9, "he carries his motion into the snap")
	assert_near(w.route_paths[wr.id][0].x, wr.position.x, 0.5, "his route starts where the snap caught him")
	# A second press snaps early.
	w.setup_formation(w.los_y)
	assert_true(w.motion_t < 0.0, "a new down resets the motion")
	assert_true(w.call_custom_play(_motion_pass(1.0)))
	w.snap()
	for i in 10:
		w.step({}, DT)
	assert_true(w.snap() and w.phase == World.Phase.LIVE, "a second press snaps before the cue")

func test_jet_sweep_hands_off_to_the_motion_man_on_the_called_side() -> void:
	for side in ["left", "right"]:
		var w := _match().world
		var bots := AI.new()
		bots.defense_enabled = false
		var qb := w.find_role(0, R.QB)
		var wr := w.athlete_at_slot(0, 1)
		var got := {}
		w.event.connect(func(n, d):
			if n == "handoff" and got.is_empty():   # (a lambda can't reassign `got`: fill it in)
				got.merge({"to": d["to"], "dx": wr.position.x - qb.position.x}))
		var play := _jet_sweep()
		play["side"] = side
		assert_true(w.call_custom_play(play))
		assert_eq(w.run_carrier(), wr, "the play names WR L the carrier")
		var sx := -1.0 if side == "left" else 1.0
		assert_eq(w.mesh_point(qb), qb.position + Vector2(sx * T.MESH_SIDE, 0), "a handoff called to the QB's %s" % side)
		bots._presnap_called = true   # the call is in (a bot offense calls its own plays)
		bots.presnap_tick(w, [], 10.0)   # the bots' snap starts the motion; the cue snaps
		assert_true(w.motion_t >= 0.0 and w.phase == World.Phase.PRESNAP, "the bot snap sends him in motion")
		for i in 300:
			bots.presnap_tick(w, [], DT)
			w.step(bots.think(w, []), DT)
			if not got.is_empty():
				break
		assert_eq(got.get("to", -1), wr.id, "the bot QB hands it to the motion man, not the RB (%s)" % side)
		assert_true(got.get("dx", 0.0) * sx > 0.3, "on the QB's %s (%.2f)" % [side, got.get("dx", 0.0)])
	var w2 := _match().world
	assert_true(w2.call_custom_play(_jet_sweep()) and w2.flip_play())
	var qb2 := w2.find_role(0, R.QB)
	assert_eq(w2.run_carrier(), w2.athlete_at_slot(0, 2), "Flip play gives it to WR R")
	assert_near(w2.mesh_point(qb2).x, qb2.position.x + T.MESH_SIDE, 0.001, "on the QB's right")

func test_option_bot_qb_keeps_it_until_a_defender_closes_then_pitches() -> void:
	for read in [false, true]:
		var w := _match().world
		var bots := AI.new()
		bots.defense_enabled = false
		var qb := w.find_role(0, R.QB)
		var back := w.find_role(0, R.RB)
		assert_true(w.call_custom_play(_option()))
		assert_true(w.is_option() and w.is_pitch(), "the option is a toss exchange (G pitches too)")
		for d in w.athletes:
			if d.team == 1:
				d.position = Vector2(d.position.x, w.los_y + 30.0)   # out of the way
		w.snap()
		var trailed := true
		var lateral := 0.0
		var pitched_at := Vector2.INF
		for i in 150:
			if read and i == 50:   # a defender squeezes the QB
				var end := w.find_role(1, R.LB)
				end.position = qb.position + Vector2(1.0, 2.0)
			if w.ball.is_held_by(qb.id):
				trailed = trailed and back.position.y <= qb.position.y - T.PITCH_TRAIL + 0.3
				lateral = qb.position.x - w.field.width * 0.5
			w.step(bots.think(w, []), DT)
			if pitched_at == Vector2.INF and w.snap_in_flight() and w.play_time > 0.5:
				pitched_at = qb.position
		assert_true(trailed, "the pitch man stays a pitch behind the QB while he has it (read %s)" % read)
		assert_true(lateral > 2.0, "the QB attacks the edge on the run side (%.1f yd)" % lateral)
		if read:
			assert_eq(w.carrier(), back, "pressed, the QB pitches and the back has it")
		else:
			assert_eq(w.carrier(), qb, "unpressed, the QB keeps it")

func test_a_qb_past_the_line_can_still_pitch_back() -> void:
	var w := _match().world
	var qb := w.find_role(0, R.QB)
	var back := w.find_role(0, R.RB)
	assert_true(w.call_custom_play(_option()))
	w.snap()
	for i in 30:
		w.step({}, DT)
	qb.position = Vector2(qb.position.x, w.los_y + 3.0)
	back.position = qb.position + Vector2(6.0, -1.0)
	assert_true(w.handoff_receiver(qb.id) != null, "G on the option pitches, from past the line too")
	var far := back.position
	back.position = qb.position + Vector2(T.PITCH_REACH - 0.5, -2.0)
	assert_eq(w.pitch_receiver(qb.id), back, "a back running away is still in reach (%.1f yd)" % T.PITCH_REACH)
	back.position = qb.position + Vector2(3.0, 1.0)
	assert_true(w.pitch_receiver(qb.id) != back, "never forward")
	back.position = far
	assert_true(w.pitch(qb.id))

## Owner feedback on #581: the carrier's path must be fully his own (reset to nothing, drawn
## from scratch, no forced lane up the middle), and a motioned receiver's route must go where
## it is clicked, back across the field included.
func test_the_carrier_path_resets_to_nothing_and_is_drawn_from_scratch() -> void:
	var p := Playbook.sanitize_play(_jet_sweep(), "offense")
	p["run"] = PackedVector2Array()   # RESET PATH / GIVE HIM THE BALL
	var kept := Playbook.sanitize_play(p, "offense")
	assert_true(not kept.is_empty() and kept.run.is_empty(), "an empty path saves: he runs free")
	for at in [Vector2(-12, 1), Vector2(-20, 4), Vector2(-20, 15)]:
		PlayPaths.click(p, 1, at, true, Vector2(-18, -1), 53.3, 25.0, false)
	assert_eq(p.run, PackedVector2Array([Vector2(-12, 1), Vector2(-20, 4), Vector2(-20, 15)]), "exactly the clicks, nothing forced")
	for i in 3:
		PlayPaths.click(p, 1, Vector2.ZERO, false, Vector2(-18, -1), 53.3, 25.0, false)
	assert_true(p.run.is_empty(), "right-click removes every point")
	for i in Playbook.MAX_POINTS + 2:
		PlayPaths.click(p, 1, Vector2(i, i), true, Vector2(-18, -1), 53.3, 25.0, false)
	assert_eq(p.run.size(), Playbook.MAX_POINTS, "up to %d points" % Playbook.MAX_POINTS)

func test_a_carrier_with_no_path_runs_free_and_a_drawn_end_around_goes_wide() -> void:
	for drawn in [false, true]:
		var w := _match().world
		var bots := AI.new()
		bots.defense_enabled = false
		var wr := w.athlete_at_slot(0, 1)
		var play := {"name": "Reverse", "kind": "run", "formation": 0, "exchange": "handoff", "carrier": 1,
			"run": PackedVector2Array([Vector2(-6, -1), Vector2(-20, 2), Vector2(-20, 14)]) if drawn else PackedVector2Array()}
		assert_true(w.call_custom_play(play), "calls with %s path" % ("a" if drawn else "no"))
		var cx := w.field.width * 0.5
		assert_near(w.run_lane().x, (cx - 6.0) if drawn else w.spot(wr).x, 0.01, "blocking aims at his lane")
		w.snap()
		var widest := 0.0
		var got := false
		for i in 240:
			w.step(bots.think(w, []), DT)
			got = got or w.carrier() == wr
			if w.carrier() == wr:
				widest = maxf(widest, cx - wr.position.x)
		assert_true(got, "the WR gets the ball (%s path)" % ("drawn" if drawn else "no"))
		assert_true(not w.route_paths.has(wr.id) if not drawn else w.route_paths.has(wr.id), "a path only when one is drawn")
		if drawn:
			assert_true(widest > 15.0, "he runs his drawn end around wide, not up the middle (%.1f yd out)" % widest)

func test_a_motion_mans_route_goes_where_it_is_clicked() -> void:
	var p := Playbook.sanitize_play(_motion_pass(1.0), "offense")   # WR L motions 10 yd right, snap at the end
	p["routes"].erase(1)
	var spot := Vector2(-18, -1)
	PlayPaths.click(p, 1, spot + Vector2(10, 6), true, spot, 53.3, 25.0, false)
	PlayPaths.click(p, 1, spot + Vector2(-4, 12), true, spot, 53.3, 25.0, false)   # back across, past his spot
	assert_eq(p.routes[1], PackedVector2Array([Vector2(0, 6), Vector2(-14, 12)]), "offsets from where the snap catches him")
	var w := _match().world
	var geo := PlayDiagram.geometry(w, p, "offense")
	var route: Array = geo.lines.filter(func(l): return l.slot == 1 and not l.get("dash", false))
	var wr_at: Vector2 = geo.dots.filter(func(d): return d.mine and d.slot == 1)[0].p
	assert_true(route[0].pts[-1].distance_to(wr_at + Vector2(-4, 12)) < 0.01, "the board draws it where it was clicked")
	assert_true(w.call_custom_play(p))
	var wr := w.athlete_at_slot(0, 1)
	var from := wr.position
	w.snap()
	while w.phase == World.Phase.PRESNAP:
		w.step({}, DT)
	assert_true(w.route_paths[wr.id][-1].distance_to(from + Vector2(-4, 12)) < 0.3, "and he runs it there")

func test_editor_clicks_draw_motion_and_the_carrier_path() -> void:
	var p := Playbook.sanitize_play(_option(), "offense")
	var start := Vector2(-18, -1)
	assert_true(PlayPaths.click(p, 1, Vector2(-10, -1), true, start, 53.3, 25.0, true))
	assert_true(PlayPaths.click(p, 1, Vector2(-4, 3), true, start, 53.3, 25.0, true))
	assert_eq(p.motion.path, PackedVector2Array([Vector2(8, 0), Vector2(14, 4)]))
	assert_eq(Playbook.sanitize_play(p, "offense").motion.path[1], Vector2(14, 0), "saved: never toward the line")
	PlayPaths.click(p, 1, Vector2.ZERO, false, start, 53.3, 25.0, true)
	PlayPaths.click(p, 1, Vector2.ZERO, false, start, 53.3, 25.0, true)
	assert_true(not p.has("motion"), "right-clicking every point away removes the motion")
	p["carrier"] = 2
	var before: int = p.run.size()
	assert_true(PlayPaths.click(p, 2, Vector2(20, 5), true, Vector2(18, -1), 53.3, 25.0, false))
	assert_eq(p.run.size(), before + 1, "board clicks draw the carrier's path, a WR's on an end around")
	assert_true(not PlayPaths.click(p, 3, Vector2(1, 1), true, Vector2.ZERO, 53.3, 25.0, false), "the RB isn't the carrier now")

func test_diagram_draws_motion_end_around_and_option() -> void:
	var w := _match().world
	var jet := PlayDiagram.geometry(w, Playbook.sanitize_play(_jet_sweep(), "offense"), "offense")
	var motion: Array = jet.lines.filter(func(l): return l.get("dash", false) and l.slot == 1)
	assert_eq(motion.size(), 1, "the motion is a dashed line from WR L")
	var run: Array = jet.lines.filter(func(l): return l.c == PlayDiagram.RUN and l.slot == 1)
	assert_eq(run.size(), 1, "the run is drawn from the carrier, WR L")
	assert_true(run[0].pts[0].x > motion[0].pts[0].x + 5.0, "from where the snap catches him, not his spot")
	var opt := PlayDiagram.geometry(w, Playbook.sanitize_play(_option(), "offense"), "offense")
	assert_eq(opt.lines.filter(func(l): return l.slot == 0).size(), 1, "the option QB's own path")

func test_flip_moves_the_motion_to_the_other_wr() -> void:
	var w := _match().world
	assert_true(w.call_custom_play(_motion_pass()) and w.flip_play())
	var wr_r := w.athlete_at_slot(0, 2)
	assert_eq(Motion.man(w), wr_r, "a flipped pass play puts WR R in motion")
	assert_near(Motion.path(w, wr_r.position)[1].x, wr_r.position.x - 10.0, 0.01, "across the other way")
	w.snap()
	for i in 120:
		w.step({}, DT)
	assert_true(w.phase == World.Phase.LIVE and wr_r.position.x < w.field.width * 0.5 + 18.0 - 4.0, "he ran it")

func test_motion_reaches_clients_as_a_flag() -> void:
	var host := _match()
	var client := _match()
	assert_true(host.world.call_custom_play(_motion_pass()))
	host.world.snap()
	Protocol.apply_snapshot(client, bytes_to_var(var_to_bytes(Protocol.encode_snapshot(host, 3))))
	assert_true(client.world.motion_t >= 0.0, "the client knows he's in motion (route art, call locks)")
	client.world.step({}, DT)   # a client world never moves him itself
	host.world.setup_formation(host.world.los_y)
	Protocol.apply_snapshot(client, bytes_to_var(var_to_bytes(Protocol.encode_snapshot(host, 4))))
	assert_true(client.world.motion_t < 0.0)
