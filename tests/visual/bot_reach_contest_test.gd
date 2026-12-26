extends "res://tests/visual/harness.gd"
## #823: a bot WR and a bot CB both reach for a contested pass, and the CB's reach breaks it up.
## Real main scene, AI and World. The sim is stepped by hand, one tick per rendered frame, with the
## bots' steering zeroed so the pair holds its marks; the reach decision and the held-reach pose are
## the game's own. The WR stands 1.5 yd left of the ball's line and the CB 1.7 yd right of it, facing
## the throw: neither touches it with automatic reach (1.2 yd). The capture comes a fixed number of
## ticks after both start reaching (frames counted from the throw, no wall clock; the camera is fixed).
## Each tick renders, as main's physics tick does, and the capture first checks that both views stand
## at their sim spots, in frame (#920: without the render the views stayed off screen).

const Athlete := preload("res://src/sim/athlete.gd")
const Tick := preload("res://src/sim/tick.gd")
const SETTLE := 12   # ticks of held reach before the capture: the catch pose blends in (player.gd CARRY_K)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.configure(3)
	game.series.start(0, 25.0)
	game.set_controlled(game.my_id)
	game.ai.reach_enabled = false
	for i in 2:
		await physics_frame
	check(game.ai.reach_enabled, "an offline match lets bots reach (main.gd sets it every tick)")
	game.set_physics_process(false)

	var w = game.world
	for a in w.athletes:
		a.position = Vector2(4.0, 22.0 + 3.0 * a.id)
		a.velocity = Vector2.ZERO
	w.get_athlete(game.my_id).position = Vector2(15.0, 20.0)
	var wr: Athlete = w.find_role(0, Athlete.Role.WR)
	var cb: Athlete = w.find_role(1, Athlete.Role.CB)
	wr.position = Vector2(13.5, 40.0)
	cb.position = Vector2(16.7, 40.0)
	cb.facing = Vector2(0, -1)
	check(not game.roster.humans().has(wr.id) and not game.roster.humans().has(cb.id) and game.controlled_id == game.my_id,
		"the WR and the CB are bots")
	w.start_live_with(game.my_id)
	var result := [""]
	w.event.connect(func(kind, data):
		if kind in ["catch", "interception", "breakup"]:
			result[0] = "%s:%d" % [kind, data.by])
	check(w.throw(game.my_id, Vector2(15.0, 40.0), 0.8), "the QB throws between them")

	var cam := Camera3D.new()
	cam.fov = 50.0
	root.add_child(cam)
	cam.global_position = Vector3(11.0, 3.4, -33.5)
	cam.look_at(Vector3(15.1, 1.0, -40.0))
	cam.make_current()

	var both := -1
	for tick in 120:
		if w.ball.state != w.Ball.State.IN_FLIGHT or (both >= 0 and tick - both >= SETTLE):
			break
		if both < 0 and wr.reaching and cb.reaching:
			both = tick
		_step(game, w)
		await process_frame
	var wr_view = game.views[wr.id]
	var cb_view = game.views[cb.id]
	check(both >= 0, "both bots reach for the contested pass (tick %d)" % both)
	check(w.ball.state == w.Ball.State.IN_FLIGHT and wr.reaching and cb.reaching, "still in the air, both still reaching")
	check(wr_view.pose.catch_reach == 1.0 and wr_view.pose.catch_weight > 0.6, "the WR's hands at full extension (%.2f)" % wr_view.pose.catch_weight)
	check(cb_view.pose.catch_reach == 1.0 and cb_view.pose.catch_weight > 0.6, "the CB's hands at full extension (%.2f)" % cb_view.pose.catch_weight)
	for pair in [[wr, wr_view, "WR"], [cb, cb_view, "CB"]]:
		var spot := Vector3(pair[0].position.x, 0.0, -pair[0].position.y)
		check(Vector2(pair[1].global_position.x, pair[1].global_position.z).distance_to(Vector2(spot.x, spot.z)) < 0.3
			and cam.is_position_in_frustum(pair[1].global_position + Vector3.UP), "the %s is drawn at his spot, in frame" % pair[2])
	await capture("bot-reach-contest")

	for tick in 60:
		if w.ball.state != w.Ball.State.IN_FLIGHT:
			break
		_step(game, w)
		await process_frame
	check(result[0] == "breakup:%d" % cb.id, "the reaching CB breaks it up (%s)" % result[0])
	finish()

## One sim tick with the bots' own inputs (reach included) and their steering zeroed, then the
## views and components take the new state, as main's own physics tick does.
func _step(game, w) -> void:
	var inputs: Dictionary = game.ai.think(w, [game.my_id])
	for id in inputs:
		inputs[id]["dir"] = Vector2.ZERO
	w.step(inputs, Tick.DT)
	game._render()
