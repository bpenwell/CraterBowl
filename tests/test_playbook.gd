extends "res://tests/test_case.gd"
## Custom playbooks: validation, custom offense (drawn routes, formation, blocks and pulls,
## handoff or pitch) and defense (rush/man/zone/spy) calls in the sim and the AI, the wire
## (cplay/cdefense actions, pre-snap snapshot carriage) and storage (src/ui/playbook_store.gd).

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const AI := preload("res://src/sim/ai.gd")
const Playbook := preload("res://src/sim/playbook.gd")
const Routes := preload("res://src/sim/routes.gd")
const Protocol := preload("res://src/net/protocol.gd")
const Store := preload("res://src/ui/playbook_store.gd")
const T := preload("res://src/sim/tuning.gd")
const Codec := preload("res://src/net/snapshot_codec.gd")   # the snapshot wire format (#164)
const R := Athlete.Role
const DT := Tick.DT

func _match(size: int = 7) -> Match:
	var world := World.new()
	Roster.new().build(world, size)
	var m := Match.new(world)
	m.start(0, 30.0)
	return m

func _pass_play() -> Dictionary:
	return {"name": "Hook Out", "kind": "pass", "formation": World.Formation.TWINS_RIGHT,
		"routes": {1: PackedVector2Array([Vector2(0, 5), Vector2(6, 5)]), 2: "SLANT", 3: "FLAT"},
		"blocks": {5: "pull_right", 6: "drive_left"}}

func _pitch_play() -> Dictionary:
	return {"name": "Toss", "kind": "run", "formation": 0, "exchange": "pitch",
		"run": PackedVector2Array([Vector2(9, -2), Vector2(13, 4), Vector2(13, 14)]),
		"blocks": {5: "pull_right", 4: "drive_left", 6: "drive_right"}}

func _defense() -> Dictionary:
	return {"name": "Fire Zone", "assign": {0: {"kind": "rush"}, 1: {"kind": "man", "man": 3},
		4: {"kind": "zone", "spot": Vector2(-5, 6)}, 6: {"kind": "spy"}}}

func _receive_snap(w: World) -> void:
	w.snap()
	for i in 30:
		w.step({}, DT)

func test_sanitize_keeps_valid_plays_and_rejects_bad_ones() -> void:
	var p := Playbook.sanitize_play(_pass_play(), "offense")
	assert_eq(p.name, "Hook Out")
	assert_eq(p.routes[2], "SLANT")
	assert_eq(p.blocks, {5: "pull_right", 6: "drive_left"})
	# (#555: an empty drawn run path is valid now, he runs free: tests/test_play_design.gd)
	for bad in [null, 3, {}, {"name": ""}, {"name": "x", "kind": "trick"}, {"name": "x", "kind": "run"},
			{"name": "x", "kind": "run", "run": "Nope"}, {"name": "x", "kind": "run", "run": [Vector2(NAN, 1)]}]:
		assert_true(Playbook.sanitize_play(bad, "offense").is_empty(), "rejects %s" % str(bad))
	var messy := Playbook.sanitize_play({"name": "  Long name that goes on and on  ", "kind": "pass", "formation": 99,
		"routes": {1: [Vector2(500, -500)] + Array(range(10)).map(func(i): return Vector2(i, i)), 0: "GO", 2: "LOOP", 3: [1, 2]},
		"blocks": {1: "pull_left", 4: "teleport", 5: "drive"}}, "offense")
	assert_eq(messy.name.length(), Playbook.MAX_NAME, "names are capped")
	assert_eq(messy.formation, 0, "unknown formation falls back to Balanced")
	assert_eq(messy.routes.keys(), [1], "only receiver slots with real routes survive")
	assert_eq(messy.routes[1].size(), Playbook.MAX_POINTS, "points are capped")
	assert_eq(messy.routes[1][0], Vector2(Playbook.COORD_LIMIT, -Playbook.COORD_LIMIT), "points are clamped")
	assert_eq(messy.blocks, {5: "drive"}, "block jobs only for line slots, from the list")
	var d := Playbook.sanitize_play({"name": "D", "assign": {0: {"kind": "man", "man": 9}, 2: {"kind": "zone", "spot": Vector2(3, -9)},
		3: {"kind": "blitz"}, 12: {"kind": "rush"}}}, "defense")
	assert_eq(d.assign, {0: {"kind": "man", "man": 1}, 2: {"kind": "zone", "spot": Vector2(3, 0)}}, "defense jobs are cleaned")

func test_custom_pass_play_sets_formation_and_drawn_routes() -> void:
	var m := _match()
	var w := m.world
	var recv := w.receivers_in_order()
	assert_true(w.call_custom_play(_pass_play()))
	assert_eq(w.play_name, "Hook Out")
	assert_eq(w.offensive_formation(), World.Formation.TWINS_RIGHT, "the play's formation is applied")
	assert_true(not w.is_run_play())
	assert_eq(w.route_of[recv[1].id], "SLANT")
	var start: Vector2 = recv[0].position
	w.snap()
	assert_eq(w.route_paths[recv[0].id], [start + Vector2(0, 5), start + Vector2(6, 5)], "drawn routes run from the receiver's spot")
	assert_true(w.route_paths.has(w.athlete_at_slot(0, 5).id), "the pulling guard gets a pull path")
	assert_true(not w.call_custom_play(_pass_play()), "no calls after the snap")

func test_flip_mirrors_drawn_routes() -> void:
	var w := _match().world
	var recv := w.receivers_in_order()
	assert_true(w.call_custom_play(_pass_play()))
	assert_true(w.flip_play())
	assert_eq(w.route_of[recv[0].id], "SLANT", "library routes swap sides")
	assert_eq(w.route_of[recv[1].id], PackedVector2Array([Vector2(0, 5), Vector2(-6, 5)]), "drawn routes swap and mirror")
	assert_eq(w.route_of[recv[2].id], "FLAT")

func test_drive_blocks_pick_their_side_and_pulls_run_behind_the_line() -> void:
	var m := _match()
	var w := m.world
	assert_true(w.call_custom_play(_pitch_play()))
	var lg := w.athlete_at_slot(0, 5)
	var rg := w.athlete_at_slot(0, 6)
	var c := w.find_role(0, R.C)
	var blocks := w.run_block_assignments()
	assert_true(not blocks.has(lg.id), "a pulling guard has no man at the snap")
	assert_true(blocks.has(c.id) and w.get_athlete(blocks[c.id]).position.x < c.position.x, "drive left takes the man to his left")
	assert_true(blocks.has(rg.id) and w.get_athlete(blocks[rg.id]).position.x >= rg.position.x - 1.0, "drive right takes the man to his right")
	assert_true(blocks[c.id] != blocks[rg.id], "one defender per blocker")
	var path := w.pull_path(lg)
	assert_true(path[0].y < w.los_y and path[1].y < w.los_y, "the pull runs behind the line")
	assert_near(path[1].x, w.run_path()[0].x, 0.01, "and turns up at the called hole")
	w.flip_play()
	assert_eq(w.block_of(lg), "pull_left", "Flip play mirrors block jobs")

func test_pitch_flies_to_the_back_and_counts_as_a_handoff() -> void:
	var m := _match()
	var w := m.world
	var qb := w.find_role(0, R.QB)
	var back := w.find_role(0, R.RB)
	var events := []
	w.event.connect(func(n, d): events.append([n, d]))
	assert_true(w.call_custom_play(_pitch_play()))
	assert_true(w.is_pitch())
	_receive_snap(w)
	back.position = qb.position + Vector2(5.0, 2.0)
	assert_true(w.handoff_receiver(qb.id) == null, "no pitch forward to a back ahead of the QB")
	back.position = qb.position + Vector2(5.0, -1.0)
	assert_eq(w.handoff_receiver(qb.id), back, "a pitch reaches a back out of handoff range")
	assert_true(Protocol.apply_action(m, qb.id, {"a": "handoff"}))
	assert_eq(w.ball.state, w.ball.State.IN_FLIGHT, "the toss is in the air")
	assert_true(w.carrier() == null and not w.forward_pass_thrown, "a pitch is not a forward pass")
	for i in int(ceil(T.PITCH_TIME / DT)) + 1:
		w.step({}, DT)
	assert_eq(w.carrier(), back, "the back catches the pitch")
	var names: Array = events.map(func(e): return e[0])
	assert_true(names.has("pitch") and names.has("handoff"), "pitch, then the handoff credit (%s)" % str(names))
	var credit: Array = events.filter(func(e): return e[0] == "handoff")
	assert_true(credit[0][1].get("pitch", false) and credit[0][1]["by"] == qb.id)
	# A plain call keeps the short handoff reach.
	var m2 := _match()
	var w2 := m2.world
	assert_true(w2.call_play("Inside Zone"))
	_receive_snap(w2)
	w2.find_role(0, R.RB).position = w2.find_role(0, R.QB).position + Vector2(5.0, -1.0)
	assert_true(w2.handoff_receiver(w2.find_role(0, R.QB).id) == null)

func test_bots_run_a_pitch_with_a_pulling_guard() -> void:
	var m := _match()
	var w := m.world
	var ai := AI.new()
	ai.defense_enabled = false
	assert_true(w.call_custom_play(_pitch_play()))
	var lg := w.athlete_at_slot(0, 5)
	var x0 := lg.position.x
	var back := w.find_role(0, R.RB)
	w.snap()
	var deepest := -INF
	for i in 50:
		w.step(ai.think(w, []), DT)
		deepest = maxf(deepest, lg.position.y)
	assert_eq(w.carrier(), back, "the bot QB pitched to the back")
	assert_true(lg.position.x > x0 + 3.0, "the guard pulled right (%.1f -> %.1f)" % [x0, lg.position.x])
	assert_true(deepest < w.los_y, "behind the line while pulling")
	for i in 60:
		w.step(ai.think(w, []), DT)
	assert_true(back.position.x > w.field.width * 0.5 + 6.0, "the back takes the edge (x %.1f)" % back.position.x)

func test_custom_defense_jobs_and_bots() -> void:
	var m := _match()
	var w := m.world
	var lb := w.athlete_at_slot(1, 0)
	var cb_l := w.athlete_at_slot(1, 1)
	var dl_l := w.athlete_at_slot(1, 4)
	var s_r := w.athlete_at_slot(1, 6)
	var cb_r := w.athlete_at_slot(1, 2)
	assert_true(Protocol.apply_action(m, lb.id, {"a": "cdefense", "d": _defense()}))
	assert_true(not Protocol.apply_action(m, w.find_role(0, R.QB).id, {"a": "cdefense", "d": _defense()}), "the offense can't call the defense")
	assert_eq(w.defense_name(), "Fire Zone")
	assert_eq(w.defense_assignment(lb).kind, "rush")
	assert_eq(w.defense_assignment(dl_l).kind, "zone")
	assert_eq(w.defense_assignment(dl_l).target, Vector2(w.field.width * 0.5 - 5.0, w.los_y + 6.0))
	assert_eq(w.defense_assignment(s_r).kind, "spy")
	assert_eq(w.defense_assignment(cb_r).kind, "man", "unlisted slots fall back to defaults (CB: man on his side)")
	var man := w.man_assignments()
	assert_eq(man[cb_l.id], w.find_role(0, R.RB).id, "CB L covers the back as drawn")
	assert_eq(man[cb_r.id], w.athlete_at_slot(0, 2).id)
	var ai := AI.new()
	var qb := w.find_role(0, R.QB)
	var y0 := dl_l.position.y
	var lb_d := lb.position.distance_to(qb.position)
	_receive_snap(w)
	for i in 30:
		w.step(ai.think(w, [qb.id]), DT)
	assert_true(dl_l.position.y > y0 + 1.5, "the DL drops into his zone instead of rushing")
	assert_true(lb.position.distance_to(qb.position) < lb_d - 1.5, "the LB rushes")

func test_recall_repeats_a_custom_call() -> void:
	var m := _match()
	var w := m.world
	assert_true(w.call_custom_play(_pass_play()))
	assert_true(w.call_custom_defense(_defense()))
	w.snap()
	w.setup_formation(w.los_y)
	assert_true(w.custom_play.is_empty(), "a new down starts on the built-in call")
	assert_true(w.recall_call(0) and w.custom_play.name == "Hook Out", "Repeat last brings the custom play back")
	assert_true(w.recall_call(1) and w.defense_name() == "Fire Zone")

func test_custom_calls_reach_clients_once_and_snapshots_stay_in_budget() -> void:
	var host := _match()
	var w := host.world
	var qb := w.find_role(0, R.QB)
	var client := _match()
	var cw := client.world
	var sent := []
	# main.gd relays every world event to clients; this is the client's end of it (playbook_caller.gd).
	w.event.connect(func(n, d):
		if n == "custom_call":
			sent.append(d)
			Protocol.receive_custom_call(cw, bytes_to_var(var_to_bytes(d))))
	var plain := Codec.encode(Protocol.encode_snapshot(host, 4)).size()
	assert_true(Protocol.sanitize_action({"a": "cplay", "d": {"name": "x", "kind": "run", "run": [Vector2(INF, 0)]}}).is_empty(),
		"a non-finite route point is refused at the gate")
	assert_true(Protocol.sanitize_action({"a": "cplay", "d": "Slants"}).is_empty())
	assert_true(Protocol.apply_action(host, qb.id, {"a": "cplay", "d": _pass_play()}))
	assert_true(not Protocol.apply_action(host, w.find_role(1, R.LB).id, {"a": "cplay", "d": _pass_play()}), "the defense can't call offense")
	assert_true(Protocol.apply_action(host, w.find_role(1, R.LB).id, {"a": "cdefense", "d": _defense()}))
	assert_true(Protocol.apply_action(host, qb.id, {"a": "flip_play"}))
	assert_eq(sent.size(), 3, "one reliable event per change (call, defense, flip)")
	var bytes := Codec.encode(Protocol.encode_snapshot(host, 5))
	assert_true(bytes.size() <= plain, "custom calls add nothing to a snapshot (%d vs %d bytes)" % [bytes.size(), plain])
	Protocol.apply_snapshot(client, Codec.decode(bytes))
	assert_eq(cw.play_name, "Hook Out")
	assert_eq(cw.route_of, w.route_of, "the routes in effect, flip included")
	assert_eq(cw.defense_name(), "Fire Zone")
	assert_eq(cw.defensive_call, "")
	assert_eq(cw.offensive_formation(), World.Formation.TWINS_RIGHT)
	w.snap()
	Protocol.apply_snapshot(client, Codec.decode(Codec.encode(Protocol.encode_snapshot(host, 6))))
	assert_true(cw.play_name == "Hook Out" and not cw.custom_play.is_empty() and not cw.is_run_play(), "the call holds through the play")
	w.setup_formation(w.los_y)
	host.world.call_play("Mesh")
	w.call_defense("cover_2")
	Protocol.apply_snapshot(client, Codec.decode(Codec.encode(Protocol.encode_snapshot(host, 7))))
	assert_true(cw.custom_play.is_empty() and cw.custom_defense.is_empty() and cw.play_name == "Mesh" and cw.defensive_call == "cover_2",
		"a built-in call replaces it")

func test_new_defense_book_matches_the_built_in_calls() -> void:
	var w := _match().world
	var book := Playbook.new_book("pb1", "defense", 7, w)
	assert_eq(book.plays.size(), w.DefensivePlaybook.CALLS.size())
	for i in book.plays.size():
		var id: String = w.DefensivePlaybook.CALLS.keys()[i]
		var copy: Dictionary = book.plays[i]
		for a in w.athletes:
			if a.team == w.offense_team:
				continue
			var built: Dictionary = w.defense_assignment(a, id)
			var mine: Dictionary = w.defense_assignment(a, copy)
			if built.kind == "zone":
				assert_eq(mine.kind, "zone", "%s slot %d" % [id, w.slot_of(a)])
				assert_true(mine.target.distance_to(built.target) < 0.01, "%s zone spot" % id)
			elif built.kind == "rush":
				assert_eq(mine.kind, "rush", "%s slot %d" % [id, w.slot_of(a)])
	var off := Playbook.new_book("pb2", "offense", 7)
	assert_eq(off.plays.size(), Routes.PLAY_NAMES.size() + Routes.RUN_NAMES.size())
	assert_true(Playbook.new_book("pb3", "offense", 3).plays.all(func(p): return p.kind == "pass"), "3v3 has no back to run")

func test_store_round_trip_and_picks() -> void:
	var path := "user://test_playbooks.cfg"
	var off := Playbook.new_book("pb1", "offense", 7)
	off.plays.append(Playbook.sanitize_play(_pass_play(), "offense"))
	var small := Playbook.new_book("pb2", "offense", 3)
	assert_true(Store.save_books([off, small], path))
	var back := Store.load_books(path)
	assert_eq(back.size(), 2)
	assert_eq(back[0], off, "a playbook survives the trip to disk")
	var picks := {Store.pick_key("offense", 7): "pb1", Store.pick_key("offense", 3): "pb1"}
	assert_eq(Store.picked(back, picks, "offense", 7).id, "pb1")
	assert_true(Store.picked(back, picks, "offense", 3).is_empty(), "a pick only applies to its own size")
	assert_true(Store.picked(back, picks, "defense", 7).is_empty())
	assert_eq(Store.new_id(back), "pb3")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))

const PlayDiagram := preload("res://src/ui/play_diagram.gd")

func _formation_book() -> Dictionary:
	return {"id": "pb9", "name": "Trips Book", "side": "offense", "size": 7,
		"formations": [{"name": "Trips Right", "spots": {1: Vector2(9, 1), 2: Vector2(14, 1), 3: Vector2(18, 1),
			4: Vector2(5, 5), 0: Vector2(0, 99), 6: Vector2(NAN, 1)}}, {"name": "", "spots": {}}],
		"plays": [{"name": "Trips Flood", "kind": "pass", "formation": 2, "routes": {1: "GO", 2: "OUT", 3: "CORNER"},
			"spots": {1: Vector2(-30, 3)}, "formation_name": "Stale"},
			{"name": "Lost", "kind": "pass", "formation": 9, "routes": {}}]}

func test_custom_formations_validate_and_resolve() -> void:
	var book := Playbook.sanitize_book(_formation_book())
	var fm: Dictionary = book.formations[0]
	assert_true(not fm.spots.has(Playbook.CENTER_SLOT), "the center never leaves the ball")
	assert_true(not fm.spots.has(6), "non-finite spots are dropped")
	assert_eq(fm.spots[0], Vector2(0, Playbook.SPOT_DEPTH.y), "depth is clamped")
	assert_eq(book.formations[1].name, "Formation 2", "a nameless formation gets one")
	assert_eq(Playbook.formation_names(book), ["Balanced", "Twins Right", "Trips Right", "Formation 2"])
	assert_true(not book.plays[0].has("spots"), "saved plays point at a formation, they don't copy it")
	assert_eq(book.plays[1].formation, 0, "a play pointing past the formations falls back to the first")
	var play := Playbook.resolve(book, book.plays[0])
	assert_eq(play.spots, fm.spots)
	assert_eq(play.formation_name, "Trips Right")
	assert_true(not Playbook.resolve(book, book.plays[1]).has("spots"), "a built-in formation adds no spots")

func test_a_custom_formation_lines_up_offense_and_defense() -> void:
	var m := _match()
	var w := m.world
	var cx := w.field.width * 0.5
	var book := Playbook.sanitize_book(_formation_book())
	var play := Playbook.resolve(book, book.plays[0])
	var qb := w.find_role(0, R.QB)
	var c := w.find_role(0, R.C)
	var c_at := c.position
	assert_true(Protocol.apply_action(m, qb.id, {"a": "cplay", "d": play}), "the call carries its formation over the wire")
	var wr_r := w.athlete_at_slot(0, 2)
	var back := w.athlete_at_slot(0, 3)
	assert_eq(wr_r.position, Vector2(cx + 14, w.los_y - 1), "WR R lines up on his drawn spot")
	assert_eq(back.position, Vector2(cx + 18, w.los_y - 1), "so does the back")
	assert_eq(c.position, c_at, "the center stays on the ball")
	assert_eq(w.current_formation(), 2, "the menu reads the custom formation")
	var dots: Array = PlayDiagram.geometry(w, play, "offense").dots.filter(func(d): return d.o and d.slot == 2)
	assert_eq(dots[0].p, Vector2(cx + 14, -1), "the diagram draws the formation")
	var start := wr_r.position
	w.snap()
	assert_eq(w.route_paths[wr_r.id][0], Routes.path_for("OUT", start, w.field.width)[0], "routes run from the new spot")
	var m2 := _match()
	var press := {"name": "Press", "formation": 1, "formation_name": "Press", "spots": {1: Vector2(-12, 1)}, "assign": {}}
	assert_true(Protocol.apply_action(m2, m2.world.find_role(1, R.LB).id, {"a": "cdefense", "d": press}))
	var cb := m2.world.athlete_at_slot(1, 1)
	assert_eq(cb.position, Vector2(m2.world.field.width * 0.5 - 12, m2.world.los_y + 1), "the defense lines up in its own formation")
