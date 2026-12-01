extends "res://tests/visual/harness.gd"
## #556: a handoff you can see. G on Inside Zone: for ball_exchange.gd's SHOW seconds the QB's
## and the back's hands meet between them and the ball slides from the QB's palm into the
## back's, then the back carries it. Captured mid-exchange: the sim is paused and the exchange
## held at its midpoint until the arms settle, so the capture doesn't depend on frame timing.

var game

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.series.start(0)
	game.set_controlled(game.my_id)
	game.input_override = Vector2.ZERO
	game.ai.defense_enabled = false
	await physics_frame
	var world = game.world
	check(game.do_action({"a": "play", "p": "Inside Zone"}), "Inside Zone called")
	_key(KEY_SPACE)
	var frames := 0
	while world.handoff_receiver(game.my_id) == null and frames < 180:
		await physics_frame
		frames += 1
	check(world.handoff_receiver(game.my_id) != null, "the back comes to the QB (%d frames)" % frames)
	var qb = world.get_athlete(game.my_id)
	var back = world.find_role(0, game.Athlete.Role.RB)
	_key(KEY_G)
	check(world.ball.is_held_by(back.id), "G hands it off")
	game.set_physics_process(false)   # freeze the play: the exchange is the subject
	var ex = game.pres.exchange
	var qv = game.views[qb.id]
	var bv = game.views[back.id]
	var cam := Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)
	for i in 45:   # hold it mid-exchange while the arms settle
		ex.t = ex.SHOW * 0.5
		var mid: Vector3 = (qv.global_position + bv.global_position) * 0.5
		var side: Vector3 = (bv.global_position - qv.global_position).cross(Vector3.UP).normalized()
		cam.global_position = mid + side * 3.6 + Vector3.UP * 1.6
		cam.look_at(mid + Vector3.UP * 1.0)
		cam.make_current()
		await process_frame
	var meet: Vector3 = qv.exchange_point
	check(meet != Vector3.INF and meet == bv.exchange_point, "both hands go to one meeting point")
	check(qv.pose.catch_weight > 0.9 and bv.pose.catch_weight > 0.9,
		"the QB extends it and the back reaches: arms %.2f / %.2f" % [qv.pose.catch_weight, bv.pose.catch_weight])
	var ball: Vector3 = game.ball_view.global_position
	check(ball.distance_to(meet) < 0.5, "the ball is out between them: %.2f yd from the meeting point" % ball.distance_to(meet))
	await capture("handoff-exchange")
	for i in 40:   # let it finish
		await process_frame
	check(ex.from < 0 and qv.exchange_point == Vector3.INF and bv.exchange_point == Vector3.INF, "the exchange ends")
	check(bv.ball_node == game.ball_view, "the back carries it")
	finish()

func _key(code: int) -> void:
	var input := InputEventKey.new()
	input.keycode = code
	input.pressed = true
	game._unhandled_key_input(input)
