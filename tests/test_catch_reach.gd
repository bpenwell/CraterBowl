extends "res://tests/test_case.gd"
## #821: holding reach changes hand range and normal movement only during an eligible Classic pass.

const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Ball := preload("res://src/sim/ball.gd")
const T := preload("res://src/sim/tuning.gd")

func _pass(team := 0, distance := 1.5) -> World:
	var w := World.new()
	var qb := w.add_athlete(0, Athlete.Role.QB, Vector2(20, 15))
	var receiver := w.add_athlete(team, Athlete.Role.WR if team == 0 else Athlete.Role.CB, Vector2(20, 35))
	w.start_live_with(qb.id)
	assert_true(w.throw(qb.id, receiver.position, 0.8), "release a real forward pass")
	w.ball.position = Vector3(receiver.position.x + distance, receiver.position.y, T.CATCH_HEIGHT)
	w.ball.velocity = Vector3.ZERO
	return w

func test_held_reach_extends_an_offensive_catch() -> void:
	var normal := _pass()
	normal.step({}, Tick.DT)
	assert_eq(normal.ball.state, Ball.State.IN_FLIGHT, "1.5 yd is outside automatic catch reach")
	var reaching := _pass()
	reaching.step({1: {"reach": true}}, Tick.DT)
	assert_true(reaching.ball.is_held_by(1), "1.5 yd is inside held catch reach")
	var automatic := _pass(0, 0.9)
	automatic.step({}, Tick.DT)
	assert_true(automatic.ball.is_held_by(1), "closer passes still catch automatically")

func test_reaching_defender_can_tip_a_wider_pass() -> void:
	var normal := _pass(1)
	normal.step({}, Tick.DT)
	assert_eq(normal.ball.state, Ball.State.IN_FLIGHT, "no clean touch at 1.5 yd by default")
	var reaching := _pass(1)
	reaching.step({1: {"reach": true}}, Tick.DT)
	assert_eq(reaching.phase, World.Phase.DEAD, "a wider reach tips the pass")
	assert_eq(reaching.ball.holder_id, -1, "a tip outside clean interception range is incomplete")

func test_reach_extends_clean_interceptions_but_preserves_short_tips() -> void:
	var distance := T.INT_RADIUS + 0.3
	var normal := _pass(1, distance)
	normal.step({}, Tick.DT)
	assert_true(not normal.ball.is_held_by(1), "outside the automatic clean interception radius")
	var reaching := _pass(1, distance)
	reaching.step({1: {"reach": true}}, Tick.DT)
	assert_true(reaching.ball.is_held_by(1), "inside the held clean interception radius")
	var short := _pass(1, distance)
	short.throw_origin = Vector2(20, 31)
	short.step({1: {"reach": true}}, Tick.DT)
	assert_eq(short.phase, World.Phase.DEAD, "short defensive touches still end the play")
	assert_eq(short.ball.holder_id, -1, "the short pass is incomplete")

func test_a_nearer_non_touching_defender_does_not_mask_reach() -> void:
	var w := _pass(1, 1.4)
	var farther := w.add_athlete(1, Athlete.Role.CB, Vector2(23, 35))
	var tips: Array[int] = []
	w.event.connect(func(kind, data):
		if kind == "breakup":
			tips.append(data.by))
	w.step({farther.id: {"reach": true}}, Tick.DT)
	assert_eq(tips, [farther.id], "the reaching defender gets the only touch")

func test_reach_cost_ends_on_release() -> void:
	var w := _pass()
	var receiver: Athlete = w.athletes[1]
	w.ball.position = Vector3(12, 65, 18)
	for i in 30:
		w.step({1: {"dir": Vector2.UP, "reach": true}}, Tick.DT)
	assert_true(receiver.reaching)
	assert_near(receiver.velocity.length(), T.RUN_SPEED * T.CATCH_REACH_SPEED_SCALE, 0.01)
	for i in 30:
		w.step({1: {"dir": Vector2.UP, "reach": false}}, Tick.DT)
	assert_true(not receiver.reaching)
	assert_near(receiver.velocity.length(), T.RUN_SPEED, 0.01)

func test_reach_excludes_the_thrower_and_chaosball() -> void:
	var w := _pass()
	w.step({0: {"reach": true}}, Tick.DT)
	assert_true(not w.athletes[0].reaching)
	w.set_ruleset("chaosball")
	w.step({1: {"reach": true}}, Tick.DT)
	assert_true(not w.athletes[1].reaching)
	assert_eq(w.ball.state, Ball.State.IN_FLIGHT)
