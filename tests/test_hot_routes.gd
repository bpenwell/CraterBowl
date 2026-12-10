extends "res://tests/test_case.gd"
## #347: the QB's pre-snap hot route. Authority (QB, offense, pre-snap, Classic pass play),
## one hot route per play, the receiver-override rule (QB wins), reset on a new call and
## the next down, flip/formation interplay, and the snapshot round trip.

const World := preload("res://src/sim/world.gd")
const Roster := preload("res://src/sim/roster.gd")
const Match := preload("res://src/sim/match.gd")
const Protocol := preload("res://src/net/protocol.gd")
const Codec := preload("res://src/net/snapshot_codec.gd")   # the snapshot wire format (#164)

func _match(size := 5, ruleset := "classic") -> Match:
	var world := World.new()
	Roster.new().build(world, size)
	world.set_ruleset(ruleset)
	var m := Match.new(world)
	m.start(0, 25.0)
	return m

func _hot(t: int, r: String) -> Dictionary:
	return {"a": "hot", "t": t, "r": r}

func test_only_the_offensive_qb_hot_routes_an_eligible_receiver_before_the_snap() -> void:
	var m := _match()
	var w := m.world
	assert_true(w.call_play("Mesh"))
	var qb := w.find_role(0, w.Athlete.Role.QB)
	var wr = w.receivers_in_order()[0]
	for a in w.athletes:
		if a != qb:
			assert_true(not Protocol.apply_action(m, a.id, _hot(wr.id, "GO")), "only the QB (not %s)" % a.id)
	assert_true(not Protocol.apply_action(m, qb.id, _hot(qb.id, "GO")), "QB can't hot-route himself")
	var lineman := w.find_role(0, w.Athlete.Role.C)
	assert_true(not Protocol.apply_action(m, qb.id, _hot(lineman.id, "GO")), "linemen aren't eligible")
	var defender = w.athletes.filter(func(a): return a.team == 1)[0]
	assert_true(not Protocol.apply_action(m, qb.id, _hot(defender.id, "GO")), "no defenders")
	for bad in [_hot(wr.id, "ZIG"), {"a": "hot", "t": float(wr.id), "r": "GO"}, {"a": "hot", "r": "GO"}, {"a": "hot", "t": wr.id, "r": 3}]:
		assert_true(Protocol.sanitize_action(bad).is_empty(), "malformed hot action rejected: %s" % str(bad))
	assert_true(Protocol.apply_action(m, qb.id, _hot(wr.id, "POST")), "QB hot-routes the left WR")
	assert_eq(w.route_of[wr.id], "POST")
	assert_eq(w.hot_route_id, wr.id, "the receiver is named as the hot route")
	assert_true(m.call_kick("punt"))
	assert_true(not Protocol.apply_action(m, qb.id, _hot(wr.id, "GO")), "no hot routes on a kick")
	assert_true(m.call_kick(""))
	assert_true(w.snap())
	assert_true(not Protocol.apply_action(m, qb.id, _hot(wr.id, "GO")), "locked once live")
	assert_eq(w.route_of[wr.id], "POST", "the hot route is the route run")
	var chaos := _match(3, "chaosball")
	var cqb := chaos.world.find_role(0, w.Athlete.Role.QB)
	assert_true(not Protocol.apply_action(chaos, cqb.id, _hot(chaos.world.receivers_in_order()[0].id, "GO")), "no hot routes in Chaosball")

func test_run_calls_have_no_hot_route() -> void:
	var m := _match()
	var w := m.world
	assert_true(w.call_play("Inside Zone"))
	var qb := w.find_role(0, w.Athlete.Role.QB)
	var rb := w.find_role(0, w.Athlete.Role.RB)
	assert_true(not Protocol.apply_action(m, qb.id, _hot(rb.id, "FLAT")), "a run call has no routes to change")

func test_qb_call_wins_over_the_receiver_and_moves_restore_the_old_route() -> void:
	var m := _match()
	var w := m.world
	assert_true(w.call_play("Slants"))
	var qb := w.find_role(0, w.Athlete.Role.QB)
	var left = w.receivers_in_order()[0]
	var right = w.receivers_in_order()[1]
	assert_true(Protocol.apply_action(m, left.id, {"a": "route", "r": "OUT"}), "receiver overrides before any hot route")
	assert_true(Protocol.apply_action(m, qb.id, _hot(left.id, "GO")))
	assert_true(not Protocol.apply_action(m, left.id, {"a": "route", "r": "CURL"}), "a hot-routed receiver can't override the QB")
	assert_eq(w.route_of[left.id], "GO")
	assert_true(Protocol.apply_action(m, right.id, {"a": "route", "r": "CURL"}), "other receivers still choose their own")
	assert_true(Protocol.apply_action(m, qb.id, _hot(left.id, "POST")), "the QB can change the hot route")
	assert_true(Protocol.apply_action(m, qb.id, _hot(right.id, "WHEEL")), "and move it to another receiver")
	assert_eq(w.hot_route_id, right.id, "one hot route per play")
	assert_eq(w.route_of[left.id], "OUT", "the first receiver gets their own route back")
	assert_eq(w.route_of[right.id], "WHEEL")
	assert_true(Protocol.apply_action(m, left.id, {"a": "route", "r": "IN"}), "and their override back")

func test_flip_moves_the_tag_formation_keeps_it_and_a_new_call_or_down_clears_it() -> void:
	var m := _match()
	var w := m.world
	assert_true(w.call_play("Flood"))
	var qb := w.find_role(0, w.Athlete.Role.QB)
	var left = w.receivers_in_order()[0]
	var right = w.receivers_in_order()[1]
	assert_true(Protocol.apply_action(m, qb.id, _hot(left.id, "GO")))
	assert_true(Protocol.apply_action(m, qb.id, {"a": "formation", "f": World.Formation.TWINS_RIGHT}))
	assert_eq(w.hot_route_id, left.id, "a formation change keeps the hot route with its player")
	assert_true(Protocol.apply_action(m, qb.id, {"a": "flip_play"}))
	assert_eq(w.route_of[right.id], "GO", "flip swaps the routes")
	assert_eq(w.hot_route_id, right.id, "the hot tag follows its route")
	assert_true(Protocol.apply_action(m, qb.id, {"a": "play", "p": "Mesh"}))
	assert_eq(w.hot_route_id, -1, "a new call clears the hot route")
	assert_true(Protocol.apply_action(m, qb.id, _hot(left.id, "CORNER")))
	assert_true(w.snap())
	w.phase = World.Phase.DEAD
	m.last_result = {"type": "incomplete"}
	m.next_play()
	assert_eq(w.hot_route_id, -1, "the next down starts with no hot route")

func test_snapshot_names_the_hot_receiver() -> void:
	var host := _match()
	var w := host.world
	assert_true(w.call_play("Curls"))
	var rb := w.find_role(0, w.Athlete.Role.RB)
	assert_true(w.hot_route(w.find_role(0, w.Athlete.Role.QB), rb.id, "WHEEL"))
	var client := _match()
	Protocol.apply_snapshot(client, Codec.decode(Codec.encode(Protocol.encode_snapshot(host, 1))))
	assert_eq(client.world.route_of, w.route_of, "routes replicate")
	assert_eq(client.world.hot_route_id, rb.id, "the hot receiver replicates")
	assert_true(w.call_play("Mesh"))
	Protocol.apply_snapshot(client, Codec.decode(Codec.encode(Protocol.encode_snapshot(host, 2))))
	assert_eq(client.world.hot_route_id, -1, "a cleared hot route clears on the client")
