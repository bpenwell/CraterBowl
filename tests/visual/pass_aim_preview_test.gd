extends "res://tests/visual/harness.gd"
## #107: target-aimed passes show where they reach catch height, even when aimed beyond range.

const Tick := preload("res://src/sim/tick.gd")
const T := preload("res://src/sim/tuning.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.set_process(false)
	game.opening_kickoff = false
	game.configure(7)
	game.series.start(0, 35.0)
	game.set_controlled(game.my_id)
	game.pov_enabled = false
	game.cam_yaw = 0.0
	_key(game, KEY_SPACE)
	var w = game.world
	for i in int(0.5 / Tick.DT):
		w.step({}, Tick.DT)
	var qb = w.carrier()
	check(qb != null and qb.id == game.my_id, "the snap reaches the passer")
	if qb == null:
		await finish()
		return
	for a in w.athletes:
		a.position = Vector2(4.0, 10.0 + a.id * 3.0)
	qb.position = Vector2(26.0, 30.0)
	w.step({}, Tick.DT)
	game._render()
	game.camera.position = Vector3(42.0, 55.0, -66.0)
	game.camera.look_at(Vector3(26.0, 0.0, -64.0))
	game.aim_distance = 24.0
	game._render_frame()
	check(game.reticle.visible and _ring(game).distance_to(game.aim_point) <= 0.5,
		"an in-range pass reaches its requested target")
	await capture("pass-aim-in-range")

	game.aim_distance = 65.0
	game._render_frame()
	var ring := _ring(game)
	check(ring.distance_to(game.aim_point) > 5.0, "the ring shows that an over-range pass falls short")
	await capture("pass-aim-out-of-range")
	_key(game, KEY_J)
	check(w.forward_pass_thrown, "J releases the aimed pass")
	for i in int(5.0 / Tick.DT):
		var previous: Vector3 = w.ball.position
		w.step({}, Tick.DT)
		var current: Vector3 = w.ball.position
		if previous.z > T.CATCH_HEIGHT and current.z <= T.CATCH_HEIGHT:
			var landing := previous.lerp(current, inverse_lerp(previous.z, current.z, T.CATCH_HEIGHT))
			check(ring.distance_to(Vector2(landing.x, landing.y)) <= 0.5,
				"the displayed ring matches the released pass at catch height")
			await finish()
			return
	check(false, "the pass descends through catch height")
	await finish()

func _ring(game) -> Vector2:
	return Vector2(game.reticle.position.x, -game.reticle.position.z)

func _key(game, code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
