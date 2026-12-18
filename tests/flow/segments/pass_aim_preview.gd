extends "res://tests/flow/segment.gd"
## #107: the aim ring predicts an over-range throw through the real target-aim input.

const Tick := preload("res://src/sim/tick.gd")

func setup() -> void:
	main.opening_kickoff = false
	main.configure(7)
	main.auto_next = false
	main.pov_enabled = false
	main.ai.defense_enabled = false
	main.ai.offense_enabled = false
	main.series.start(0, 35.0)
	main.set_controlled(main.my_id)

func steps() -> Array:
	return [[3, func(): flow._key(KEY_SPACE)], [40, _throw_at_far_target]]

func _throw_at_far_target() -> void:
	var w = main.world
	var qb = w.carrier()
	check(qb != null and qb.id == main.my_id, "the snap reaches the passer")
	if qb == null:
		return
	for a in w.athletes:
		a.position = Vector2(4.0, 10.0 + a.id * 3.0)
	qb.position = Vector2(26.0, 30.0)
	var requested: Vector2 = qb.position + Vector2(0.0, 65.0)
	main.aim_point = requested
	main._update_arc()
	var ring := Vector2(main.reticle.position.x, -main.reticle.position.z)
	check(main.reticle.visible, "the aim ring is visible before release")
	check(main.aim_point == requested, "drawing the preview keeps the requested target")
	flow._key(KEY_J)
	check(w.forward_pass_thrown, "J releases the target-aimed pass")
	for i in int(5.0 / Tick.DT):
		var previous: Vector3 = w.ball.position
		w.step({}, Tick.DT)
		var current: Vector3 = w.ball.position
		if previous.z > main.T.CATCH_HEIGHT and current.z <= main.T.CATCH_HEIGHT:
			var crossing := previous.lerp(current, inverse_lerp(previous.z, current.z, main.T.CATCH_HEIGHT))
			var error := ring.distance_to(Vector2(crossing.x, crossing.y))
			check(error <= 0.5, "aim ring is within half a yard of the released pass (%.2f yd)" % error)
			return
	check(false, "the pass descends through catch height")
