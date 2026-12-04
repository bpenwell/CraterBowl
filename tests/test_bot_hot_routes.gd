extends "res://tests/test_case.gd"
## #482: a bot QB reads the pre-snap look (src/sim/ai_hot_route.gd). A linebacker walked up into
## the box gets exactly one hot route, the WR on his side to a SLANT, and it holds through the snap.
## A built-in blitz call shows that look on its own (#674). A base look, a run call and a human
## offense get none.

const World := preload("res://src/sim/world.gd")
const Match := preload("res://src/sim/match.gd")
const Roster := preload("res://src/sim/roster.gd")
const Routes := preload("res://src/sim/routes.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const AI := preload("res://src/sim/ai.gd")
const DT := 1.0 / 60.0
const R := Athlete.Role

func _match(size := 7) -> Match:
	var w := World.new()
	Roster.new().build(w, size)
	var m := Match.new(w)
	m.start(0, 25.0)
	return m

## Presnap ticks on 1st & 10 (the bots call Mesh); stops short of the bots' snap (AI_SNAP_DELAY).
func _presnap(w, ai, ticks := 30, humans := []) -> void:
	for i in ticks:
		ai.presnap_tick(w, humans, DT, 1, 10.0)

func _snap(w, ai) -> void:
	for i in 300:
		ai.presnap_tick(w, [], DT, 1, 10.0)
		if w.phase == World.Phase.LIVE:
			return

## Ids of the receivers whose route is no longer the called play's.
func _changed(w) -> Array:
	var called: Array = Routes.PLAYBOOK[w.play_name]
	var recv: Array = w.receivers_in_order()
	var out := []
	for i in recv.size():
		if w.route_of.get(recv[i].id) != called[i]:
			out.append(recv[i].id)
	return out

func _walk_up(w, a, dx: float) -> void:
	a.position = Vector2(w.field.width * 0.5 + dx, w.los_y + 1.5)

func test_base_look_keeps_the_called_routes() -> void:
	for size in [3, 5, 7]:
		var w := _match(size).world
		var ai := AI.new()
		_snap(w, ai)
		assert_eq(w.phase, World.Phase.LIVE, "%dv%d: the bots snap" % [size, size])
		assert_eq(w.play_name, "Mesh", "%dv%d: 1st & 10 call" % [size, size])
		assert_eq(w.hot_route_id, -1, "%dv%d: no hot route against a base look" % [size, size])
		assert_eq(_changed(w), [], "%dv%d: every route as called" % [size, size])

func test_walked_up_linebacker_gets_exactly_one_hot_route() -> void:
	var w := _match().world
	var ai := AI.new()
	_presnap(w, ai, 1)
	assert_eq(w.play_name, "Mesh", "the bot QB has called Mesh")
	_walk_up(w, w.find_role(1, R.LB), 2.0)   # right of the ball
	_presnap(w, ai)
	var right = w.receivers_in_order()[1]
	assert_eq(w.hot_route_id, right.id, "the WR on the blitzer's side is hot")
	assert_eq(w.route_of[right.id], "SLANT", "to a quick SLANT")
	assert_eq(_changed(w), [right.id], "exactly one route changed")
	_walk_up(w, w.find_role(1, R.S), -3.0)   # a second look on the other side
	_presnap(w, ai)
	assert_eq(w.hot_route_id, right.id, "one hot route per play: it doesn't move")
	assert_eq(_changed(w), [right.id], "still one route changed")
	_snap(w, ai)
	assert_eq(w.phase, World.Phase.LIVE, "the bots snap the hot-routed play")
	assert_eq(w.route_of[right.id], "SLANT", "the hot route is the route run")

## #674: a built-in blitz call walks the LB up on its own, so the same read answers it.
func test_built_in_blitz_call_gets_a_hot_route() -> void:
	for blitz in ["edge_blitz", "goal_blitz"]:
		var w := _match().world
		var ai := AI.new()
		_presnap(w, ai, 1)
		assert_true(w.call_defense(blitz))
		_presnap(w, ai)
		assert_true(w.hot_route_id >= 0, "%s: the bot QB reads the called blitz" % blitz)
		assert_eq(w.route_of.get(w.hot_route_id), "SLANT", "%s: to a quick SLANT" % blitz)
		assert_eq(_changed(w), [w.hot_route_id], "%s: exactly one route changed" % blitz)

func test_no_hot_route_on_a_run_call_or_for_a_human_offense() -> void:
	var w := _match().world
	var ai := AI.new()
	_presnap(w, ai, 1)
	assert_true(w.call_play("Inside Zone"))
	_walk_up(w, w.find_role(1, R.LB), 0.0)
	_presnap(w, ai)
	assert_eq(w.hot_route_id, -1, "a run call has no routes to change")
	var h := _match().world
	var qb := h.find_role(0, R.QB)
	_walk_up(h, h.find_role(1, R.LB), 0.0)
	_presnap(h, AI.new(), 30, [qb.id])
	assert_eq(h.hot_route_id, -1, "a human QB makes his own calls")
