extends "res://tests/test_case.gd"
## Both huddles (src/sim/huddle.gd, Match.huddles): the rings on each side of the ball while the
## calls are picked, breaking on a call and jogging to the line, a snap from the huddle that lines
## everyone up first (same snapped state as a down without a huddle), the automatic playbook call
## that keeps it, bots huddling before their call, and the snapshot bits a client reads. #542: the
## defense keeps its huddle until its own call (at most DEF_HUDDLE_TIME after the offense breaks),
## a snap waits for it, and every defensive call lines the defense up in that call's formation.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const AI := preload("res://src/sim/ai.gd")
const Huddle := preload("res://src/sim/huddle.gd")
const Protocol := preload("res://src/net/protocol.gd")
const T := preload("res://src/sim/tuning.gd")
const Codec := preload("res://src/net/snapshot_codec.gd")   # the snapshot wire format (#164)
const R := Athlete.Role
const DT := Tick.DT

func _match(huddles := true, size := 7) -> Match:
	var w := World.new()
	Roster.new().build(w, size)
	var m := Match.new(w)
	m.huddles = huddles
	m.start(0, 30.0)
	return m

func _offense(w: World) -> Array:
	return w.athletes.filter(func(a): return a.team == w.offense_team)

func test_both_teams_gather_on_their_side_of_the_ball() -> void:
	var w := _match().world
	assert_eq(w.huddle, Huddle.IN)
	assert_eq(w.def_huddle, Huddle.IN)
	var mine := Vector2(w.field.width * 0.5, w.los_y - T.HUDDLE_DEPTH)
	var theirs := Vector2(w.field.width * 0.5, w.los_y + T.HUDDLE_DEPTH)
	for a in w.athletes:
		var middle := mine if a.team == w.offense_team else theirs
		assert_true(a.position.distance_to(middle) < 2.5, "%d stands in his team's ring" % a.id)
		assert_true(w.spot(a).distance_to(w.alignment(a)) < 0.01, "his spot is where he lines up")
	assert_true(Vector2(w.ball.position.x, w.ball.position.y).distance_to(Vector2(w.field.width * 0.5, w.los_y)) < 0.01,
		"the ball waits on its spot")
	var qb := w.find_role(0, R.QB)
	var at := qb.position
	w.step({qb.id: {"dir": Vector2(1, 0), "sprint": true}}, DT)
	assert_eq(qb.position, at, "nobody walks out of the huddle on his own")
	var cb := w.find_role(1, R.CB)
	assert_true(not w.can_break_stance(cb), "a defender can't roam out of the huddle")

func test_a_call_breaks_it_and_they_jog_to_the_line() -> void:
	var m := _match()
	var w := m.world
	var qb := w.find_role(0, R.QB)
	var spots := {}
	for a in w.athletes:
		spots[a.id] = w.spot(a)
	assert_true(Protocol.apply_action(m, qb.id, {"a": "play", "p": "Slants"}))
	assert_eq(w.huddle, Huddle.BREAK)
	assert_eq(w.def_huddle, Huddle.BREAK, "a bot defense lines up as the offense comes out")
	w.step({}, DT)
	var wr: Athlete = w.receivers_in_order()[0]
	assert_near(wr.velocity.length(), T.HUDDLE_JOG_SPEED, 0.01, "breaking: they jog")
	for i in Tick.RATE * 6:
		if w.huddle == Huddle.NONE and w.def_huddle == Huddle.NONE:
			break
		w.step({}, DT)
	assert_eq(w.huddle, Huddle.NONE)
	assert_eq(w.def_huddle, Huddle.NONE)
	assert_eq(w.phase, World.Phase.PRESNAP, "still before the snap")
	for a in w.athletes:
		assert_true(a.position.distance_to(spots[a.id]) < 0.01 and a.velocity == Vector2.ZERO, "%d set on his spot" % a.id)
	assert_true(w.can_break_stance(w.find_role(1, R.CB)), "set on the line, a defender may roam again")

func test_a_defensive_call_breaks_only_the_defense() -> void:
	var m := _match()
	var w := m.world
	var lb := w.find_role(1, R.LB)
	assert_true(Protocol.apply_action(m, lb.id, {"a": "defense", "p": "cover_3"}))
	assert_eq(w.def_huddle, Huddle.BREAK, "the defense has its call: to the line")
	assert_eq(w.huddle, Huddle.IN, "the offense is still picking")
	var cb := w.find_role(1, R.CB)
	assert_true(w.break_stance(cb.id) and not w.lineup.has(cb.id) and not cb.set_lock,
		"once it breaks, a defender may roam from where he is instead of jogging out")
	var auto := {"name": "Auto", "assign": {}}
	var m2 := _match()
	assert_true(Protocol.apply_action(m2, m2.world.find_role(1, R.LB).id, {"a": "cdefense", "d": auto, "h": true}))
	assert_eq(m2.world.def_huddle, Huddle.IN, "the playbook's automatic call keeps the defense huddled")

func test_a_bot_defense_breaks_on_its_own() -> void:
	var m := _match()
	var w := m.world
	var qb := w.find_role(0, R.QB)
	var ai := AI.new()
	var t := 0.0
	while t < T.AI_HUDDLE_TIME + 2.0 * DT:
		ai.presnap_tick(w, [qb.id], DT, m.downs.down, m.downs.distance())
		t += DT
	assert_eq(w.def_huddle, Huddle.BREAK, "a bot defense breaks after AI_HUDDLE_TIME")
	assert_eq(w.huddle, Huddle.IN, "a human offense still picks its own play")
	var m2 := _match()
	var ai2 := AI.new()
	var lb := m2.world.find_role(1, R.LB)
	for i in int((T.AI_HUDDLE_TIME + 0.5) / DT):
		ai2.presnap_tick(m2.world, [lb.id], DT, m2.downs.down, m2.downs.distance())
	assert_true(m2.world.defense_picks and m2.world.huddle == Huddle.BREAK, "the bot offense breaks")
	assert_eq(m2.world.def_huddle, Huddle.IN, "#542: with a human defender the defense keeps its huddle until its call")

## #542: a human defense keeps its huddle while a bot offense breaks and snaps on its clock; it gets
## DEF_HUDDLE_TIME, then breaks on the call in effect, and only once it's set does the bot snap.
func test_a_human_defense_gets_its_time_and_the_snap_waits() -> void:
	var m := _match()
	var w := m.world
	var lb := w.find_role(1, R.LB)
	var ai := AI.new()
	ai.snaps_on_clock = true
	while w.huddle == Huddle.IN:
		ai.presnap_tick(w, [lb.id], DT, m.downs.down, m.downs.distance())
		w.step({}, DT)
	assert_eq(w.def_huddle, Huddle.IN, "the bot offense breaks; the defense is still picking")
	for i in int(T.DEF_HUDDLE_TIME / DT) - 2:
		ai.presnap_tick(w, [lb.id], DT, m.downs.down, m.downs.distance())
		w.step({}, DT)
	assert_eq(w.def_huddle, Huddle.IN, "still in its huddle just short of DEF_HUDDLE_TIME")
	assert_true(not ai.snap(w) and not w.snap(), "nobody snaps on a defense still in its huddle")
	for i in 4:
		w.step({}, DT)
	assert_eq(w.def_huddle, Huddle.BREAK, "time's up: it breaks on the call in effect")
	assert_true(not ai.snap(w), "a bot offense lets it get set")
	for i in Tick.RATE * 6:
		if w.def_huddle == Huddle.NONE:
			break
		w.step({}, DT)
	assert_eq(w.def_huddle, Huddle.NONE)
	assert_true(ai.snap(w) and w.phase == World.Phase.LIVE, "then the bot snaps")

func test_a_human_snap_waits_for_the_defense_to_call() -> void:
	var m := _match()
	var w := m.world
	var qb := w.find_role(0, R.QB)
	w.defense_picks = true   # a human on defense (AI.presnap_tick sets it in a match)
	assert_true(Protocol.apply_action(m, qb.id, {"a": "play", "p": "Slants"}))
	assert_eq(w.def_huddle, Huddle.IN, "the offense breaks; a human defense keeps its huddle")
	assert_true(not Protocol.apply_action(m, qb.id, {"a": "snap"}) and w.phase == World.Phase.PRESNAP,
		"the offense is out, the defense is still picking: Space waits")
	assert_true(Protocol.apply_action(m, w.find_role(1, R.LB).id, {"a": "defense", "p": "cover_3"}))
	assert_true(Protocol.apply_action(m, qb.id, {"a": "snap"}) and w.phase == World.Phase.LIVE,
		"it called: Space snaps (lining up anyone still jogging out)")

## #542: a defensive call lines the defense up in its own formation, back to Base from a custom one.
func test_a_call_from_another_formation_lines_the_defense_up_in_it() -> void:
	var m := _match()
	var w := m.world
	var lb := w.find_role(1, R.LB)
	var cb := w.find_role(1, R.CB)
	var base := w.spot(cb)
	var press := {"name": "Press", "formation": 1, "formation_name": "Press", "spots": {w.slot_of(cb): Vector2(0.0, 1.5)}, "assign": {}}
	var press_at := Vector2(w.field.width * 0.5, w.los_y + 1.5)
	assert_true(Protocol.apply_action(m, lb.id, {"a": "cdefense", "d": press, "h": true}))
	assert_true(w.spot(cb).distance_to(press_at) < 0.01, "in the huddle, his spot moves to the Press formation")
	assert_true(Protocol.apply_action(m, lb.id, {"a": "defense", "p": "cover_3"}))
	assert_true(w.spot(cb).distance_to(base) < 0.01, "a built-in call puts him back on his Base spot")
	for i in Tick.RATE * 6:
		if w.def_huddle == Huddle.NONE:
			break
		w.step({}, DT)
	assert_true(Protocol.apply_action(m, lb.id, {"a": "cdefense", "d": press}))
	assert_true(cb.position.distance_to(press_at) < 0.01, "set on the line, a Press call moves him there")
	assert_true(Protocol.apply_action(m, lb.id, {"a": "cdefense", "d": {"name": "Zone", "formation": 0, "assign": {}}}))
	assert_true(cb.position.distance_to(base) < 0.01, "a custom call in Base puts him back")

func test_a_formation_pick_in_the_huddle_moves_their_spots() -> void:
	var m := _match()
	var w := m.world
	var qb := w.find_role(0, R.QB)
	var rx := w.receivers_in_order()
	var in_ring: Vector2 = rx[0].position
	assert_true(Protocol.apply_action(m, qb.id, {"a": "formation", "f": World.Formation.TWINS_RIGHT}))
	assert_eq(w.huddle, Huddle.IN, "picking a formation is still picking: they stay in")
	assert_eq(rx[0].position, in_ring)
	assert_true(w.spot(rx[0]).x > w.field.width * 0.5, "his spot moved right")
	assert_eq(w.offensive_formation(), World.Formation.TWINS_RIGHT)

func test_a_snap_from_the_huddle_is_a_snap_from_the_line() -> void:
	var a := _match(true)
	var b := _match(false)
	a.start(0, 30.0)   # a new down while still huddled hands every facing back (no leak)
	b.start(0, 30.0)
	assert_true(Protocol.apply_action(a, a.world.find_role(0, R.QB).id, {"a": "snap"}), "Space snaps from the huddle")
	b.world.snap()
	for i in 90:
		a.world.step({}, DT)
		b.world.step({}, DT)
	for i in a.world.athletes.size():
		var x: Athlete = a.world.athletes[i]
		var y: Athlete = b.world.athletes[i]
		assert_true(x.position.distance_to(y.position) < 0.0001 and x.facing.distance_to(y.facing) < 0.0001,
			"athlete %d plays out the same as without a huddle" % i)
	assert_eq(a.world.ball.position, b.world.ball.position)

func test_the_automatic_playbook_call_keeps_the_huddle() -> void:
	var m := _match()
	var w := m.world
	var qb := w.find_role(0, R.QB)
	var play := {"name": "Quick", "kind": "pass", "formation": 0, "routes": {1: "SLANT"}}
	assert_true(Protocol.apply_action(m, qb.id, {"a": "cplay", "d": play, "h": true}))
	assert_eq(w.huddle, Huddle.IN, "the down opens on the playbook's play, still huddled")
	assert_true(Protocol.apply_action(m, qb.id, {"a": "cplay", "d": play}))
	assert_eq(w.huddle, Huddle.BREAK, "a player's pick breaks it")

func test_bots_huddle_before_they_call() -> void:
	var m := _match()
	var w := m.world
	var ai := AI.new()
	var t := 0.0
	while t < T.AI_HUDDLE_TIME - 2.0 * DT:
		ai.presnap_tick(w, [], DT, m.downs.down, m.downs.distance())
		t += DT
	assert_eq(w.huddle, Huddle.IN, "the bots talk it over first")
	for i in 4:
		ai.presnap_tick(w, [], DT, m.downs.down, m.downs.distance())
	assert_eq(w.huddle, Huddle.BREAK, "then call it and break")

func test_no_huddle_without_scrimmage_or_in_chaosball() -> void:
	var w := World.new()
	w.set_ruleset("chaosball")
	Roster.new().build(w, 3)
	var m := Match.new(w)
	m.huddles = true
	m.start(0, 30.0)
	assert_eq(w.huddle, Huddle.NONE, "Chaosball lines up as before")
	var plain := _match(false)
	assert_eq(plain.world.huddle, Huddle.NONE, "no huddle unless the match asks for it")

func test_snapshots_tell_clients_about_the_huddle() -> void:
	var host := _match()
	var w := host.world
	assert_true(Protocol.apply_action(host, w.find_role(0, R.QB).id, {"a": "formation", "f": World.Formation.TWINS_RIGHT}))
	var client := _match(false)
	Protocol.apply_snapshot(client, Codec.decode(Codec.encode(Protocol.encode_snapshot(host, 3))))
	var cw := client.world
	assert_eq(cw.huddle, Huddle.IN)
	assert_eq(cw.def_huddle, Huddle.IN)
	assert_eq(cw.offensive_formation(), World.Formation.TWINS_RIGHT, "the formation the huddle hides")
	for i in w.athletes.size():
		assert_true(cw.spot(cw.athletes[i]).distance_to(w.spot(w.athletes[i])) < 0.01, "client knows where %d lines up" % i)
	w.snap()
	Protocol.apply_snapshot(client, Codec.decode(Codec.encode(Protocol.encode_snapshot(host, 4))))
	assert_eq(cw.huddle, Huddle.NONE)
	assert_eq(cw.def_huddle, Huddle.NONE)
