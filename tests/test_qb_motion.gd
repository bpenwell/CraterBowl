extends "res://tests/test_case.gd"
## #348: the QB's own pre-snap motion (Motion.send, the "motion" action). One receiver, a step
## straight back then along the line (never toward it, the neutral zone holds), everyone else
## set, no snap cue (he stops and sets; the QB snaps), calls locked while he moves, illegal
## senders / targets / moments refused, the wire, and the next down's reset.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Motion := preload("res://src/sim/motion.gd")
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

func test_qb_sends_one_receiver_across_never_toward_the_line() -> void:
	var m := _match()
	var w := m.world
	var qb := w.find_role(0, R.QB)
	var wr: Athlete = w.receivers_in_order()[0]
	assert_true(w.call_play("Slants"))
	assert_eq(Motion.prompt(w, qb), "{motion} MOTION", "the QB is told he can send a man in motion")
	var events := []
	w.event.connect(func(n, d): events.append([n, d]))
	var others := {}
	for a in w.athletes:
		if a != wr:
			others[a.id] = a.position
	var from := wr.position
	var bx: float = w.ball.position.x
	assert_true(Protocol.apply_action(m, qb.id, {"a": "motion", "t": -1}), "the QB's motion action is accepted")
	assert_true(w.motion_t >= 0.0 and w.motion_id == wr.id, "no target: the left WR goes")
	assert_eq(events[-1], ["motion", {"by": wr.id, "qb": qb.id}])
	assert_eq(Motion.prompt(w, qb), "IN MOTION  ·  {snap} SNAP")
	assert_eq(Motion.prompt(w, wr), "IN MOTION")
	assert_eq(Motion.prompt(w, qb, "{spike} SPIKE"), "{spike} SPIKE", "a clock-play hint wins")
	assert_true(not w.call_play("Mesh") and not w.flip_play() and not w.choose_formation(qb, World.Formation.TWINS_RIGHT),
		"no audible, flip or shift once he moves")
	assert_true(not Motion.send(w, qb, w.receivers_in_order()[1].id), "one man in motion at a time")
	var prev_y := wr.position.y
	var forward := false
	var lateral := false
	for i in 600:
		w.step({}, DT)
		forward = forward or wr.position.y > prev_y + 0.0001 or wr.position.y > w.los_y - T.NEUTRAL_ZONE_HALF
		lateral = lateral or (wr.velocity.x != 0.0 and absf(wr.velocity.y) < 0.001)
		prev_y = wr.position.y
	assert_true(not forward, "never toward the line, never into the neutral zone")
	assert_true(lateral, "he runs parallel to the line")
	assert_eq(w.phase, World.Phase.PRESNAP, "no cue: the QB's motion never snaps by itself")
	assert_near(wr.position.x, 2.0 * bx - from.x, 0.05, "across to the mirror of his spot")
	assert_near(wr.position.y, w.los_y - T.MOTION_DEPTH, 0.05, "behind the line, in front of the QB")
	assert_eq(wr.velocity, Vector2.ZERO, "his motion is over: he's set")
	assert_eq(wr.facing, Vector2(0, 1), "...facing upfield")
	for a in w.athletes:
		if others.has(a.id):
			assert_eq(a.position, others[a.id], "athlete %d stays set" % a.id)
	assert_true(w.snap() and w.phase == World.Phase.LIVE, "the QB snaps when he likes")
	assert_near(w.route_paths[wr.id][0].x, wr.position.x, 1.5, "his route starts from where the motion put him")

func test_a_snap_mid_motion_carries_him_along_the_line() -> void:
	var m := _match(5)
	var w := m.world
	var qb := w.find_role(0, R.QB)
	var wr: Athlete = w.receivers_in_order()[1]
	assert_true(Motion.send(w, qb, wr.id), "a picked receiver (the right WR)")
	for i in 40:
		w.step({}, DT)
	assert_true(wr.velocity.x < -T.MOTION_SPEED * 0.9 and wr.velocity.y == 0.0, "the right WR jogs left along the line")
	assert_true(w.snap() and w.phase == World.Phase.LIVE, "Space snaps while he moves")

func test_illegal_motion_is_refused() -> void:
	var m := _match()
	var w := m.world
	var qb := w.find_role(0, R.QB)
	var wr: Athlete = w.receivers_in_order()[0]
	var rb := w.find_role(0, R.RB)
	assert_true(not Motion.send(w, wr, -1), "only the QB sends a man in motion")
	assert_true(not Motion.send(w, w.find_role(1, R.CB), -1), "never the defense")
	assert_true(not Motion.send(w, qb, w.find_role(0, R.OL).id), "never a lineman")
	assert_true(not Motion.send(w, qb, qb.id), "never the QB himself")
	assert_true(not Motion.send(w, qb, w.find_role(1, R.CB).id), "never a defender")
	assert_true(not Motion.send(w, qb, 999), "never a missing id")
	assert_true(not Protocol.apply_action(m, qb.id, {"a": "motion", "t": "1"}) and not Protocol.apply_action(m, qb.id, {"a": "motion"})
		and not Protocol.apply_action(m, qb.id, {"a": "motion", "t": 1.0}), "the wire needs an int target")
	w.huddle = w.Huddle.IN
	assert_true(not Motion.send(w, qb, -1) and Motion.prompt(w, qb) == "", "not from the huddle: no call yet")
	w.huddle = w.Huddle.NONE
	assert_true(w.call_kick("punt") and not Motion.send(w, qb, -1), "not on a kick play")
	assert_true(w.call_kick("") and w.call_custom_play({"name": "Drawn", "kind": "pass", "formation": 0, "routes": {1: "GO"},
		"motion": {"slot": 1, "path": PackedVector2Array([Vector2(6, 0)]), "snap": 1.0}}), "a play with its own drawn motion")
	assert_true(not Motion.send(w, qb, -1) and Motion.prompt(w, qb) == "", "...keeps it: no second man")
	assert_true(w.call_play("Inside Zone"), "a run play")
	rb.position.x = w.ball.position.x   # right behind the ball: no mirror spot to go to
	assert_true(Motion.send(w, qb, rb.id), "the RB may go in motion")
	assert_near(w.motion_pts[-1].x, rb.position.x + T.MOTION_OUT, 0.01, "from behind the ball, out to the side")
	w.setup_formation(w.los_y)
	assert_true(w.snap() and not Motion.send(w, qb, -1) and Motion.prompt(w, qb) == "", "not once the ball is live")

func test_a_motion_call_while_jogging_out_sets_the_offense_first() -> void:
	var w := _match().world
	var qb := w.find_role(0, R.QB)
	var spots := {}
	for a in w.athletes:
		spots[a.id] = a.position
	w.Huddle.gather(w)
	w.break_huddle()
	for i in 10:
		w.step({}, DT)
	assert_eq(w.huddle, w.Huddle.BREAK, "the offense is jogging to the line")
	assert_true(Motion.send(w, qb, -1), "the QB's motion call is taken")
	assert_eq(w.huddle, w.Huddle.NONE, "his offense is set at once")
	for a in w.athletes:
		if a.team == 0:
			assert_true(a.position.distance_to(spots[a.id]) < 0.01, "athlete %d on his spot" % a.id)
	assert_true(w.motion_pts[0].distance_to(spots[w.motion_id]) < 0.01, "the motion starts from his spot")

func test_the_next_down_resets_the_motion_and_the_wire_carries_it() -> void:
	var host := _match()
	var client := _match()
	var w := host.world
	var qb := w.find_role(0, R.QB)
	var wr: Athlete = w.receivers_in_order()[0]
	var spot := wr.position
	assert_true(Motion.send(w, qb, -1))
	for i in 30:
		w.step({}, DT)
	Protocol.apply_snapshot(client, bytes_to_var(var_to_bytes(Protocol.encode_snapshot(host, 3))))
	assert_true(client.world.motion_t >= 0.0, "a client knows he's in motion (call locks)")
	assert_near(client.world.get_athlete(wr.id).position.distance_to(wr.position), 0.0, 0.05, "...and where he is (route art)")
	assert_true(not client.world.call_play("Mesh"), "the client's call is locked too")
	w.snap()
	w.setup_formation(w.los_y)
	assert_true(w.motion_t < 0.0 and wr.position.distance_to(spot) < 0.01, "a new down: no motion, he's back on his spot")
	Protocol.apply_snapshot(client, bytes_to_var(var_to_bytes(Protocol.encode_snapshot(host, 4))))
	assert_true(client.world.motion_t < 0.0, "the client's flag clears")
	assert_true(Motion.send(w, qb, -1), "and the QB may send him again")
