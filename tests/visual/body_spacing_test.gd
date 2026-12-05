extends "res://tests/visual/harness.gd"
## #458: bodies stay a body apart. A rusher driven into his blocker by a backer stays out of
## the blocker's body, and a scrum on a loose ball keeps its torsos apart. The world is stepped
## by hand (no AI, no physics process) and poses are frozen, so both captures are reproducible.

const Tick := preload("res://src/sim/tick.gd")
const Ball := preload("res://src/sim/ball.gd")
const GAP := 0.85   # yd between body centres: BODY_RADIUS * 2 less a few cm for a crowd still driving in

var game

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(5)
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	game.set_controlled(game.my_id)
	await physics_frame
	var snap := InputEventKey.new()
	snap.keycode = KEY_SPACE
	snap.pressed = true
	game._unhandled_key_input(snap)
	var world = game.world
	check(world.phase == world.Phase.LIVE, "Space snaps the ball")
	game.set_physics_process(false)
	for i in 35:
		world.step({}, Tick.DT)
	var x: float = world.field.width * 0.5
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.make_current()

	# A block: the backer drives the rusher into the center.
	var blocker = world.find_role(0, game.Athlete.Role.C)
	var rusher = world.find_role(1, game.Athlete.Role.DL)
	var backer = world.find_role(1, game.Athlete.Role.LB)
	blocker.position = Vector2(x, 39.6)
	blocker.facing = Vector2.DOWN
	rusher.position = Vector2(x, 40.5)
	rusher.facing = Vector2.UP
	backer.position = Vector2(x + 0.2, 41.4)
	backer.facing = Vector2.UP
	var rush := {"dir": Vector2.UP, "sprint": true}
	var worst := INF
	for i in 20:
		world.step({rusher.id: rush, backer.id: rush}, Tick.DT)
		worst = minf(worst, rusher.position.distance_to(blocker.position))
	check(rusher.engaged_with == blocker.id, "the rusher is blocked")
	check(worst >= GAP, "rusher and blocker stay a body apart (closest %.3f yd)" % worst)
	var focus := Vector3(blocker.position.x, 1.0, -(blocker.position.y + rusher.position.y) * 0.5)
	camera.look_at_from_position(focus + Vector3(4.6, 0.7, 0.8), focus)
	await _capture_pose("body-spacing-block")

	# A loose ball with eight players driving in on it from every side.
	var spot := Vector2(x, 52.0)
	world.ball.state = Ball.State.LOOSE
	world.ball.holder_id = -1
	world.ball.position = Vector3(spot.x, spot.y, 0.0)
	world.ball.velocity = Vector3.ZERO
	var pile: Array = []
	for a in world.athletes:
		a.engaged_with = -1
		if a.role != game.Athlete.Role.QB and pile.size() < 8:
			pile.append(a)
	for k in pile.size():
		pile[k].position = spot + Vector2.from_angle(TAU * k / pile.size()) * 3.0
	worst = INF
	for i in 45:
		var inputs := {}
		for a in pile:
			inputs[a.id] = {"dir": (spot - a.position).normalized(), "sprint": true}
		world.step(inputs, Tick.DT)
		for p in pile.size():
			for q in range(p + 1, pile.size()):
				worst = minf(worst, pile[p].position.distance_to(pile[q].position))
	check(worst >= GAP, "the pile keeps its bodies apart (closest %.3f yd)" % worst)
	focus = Vector3(spot.x, 0.8, -spot.y)
	camera.look_at_from_position(focus + Vector3(4.0, 3.4, 3.0), focus)
	await _capture_pose("body-spacing-pile")
	finish()

## Show the sim as it stands (placed twice: no interpolation between ticks), poses frozen.
func _capture_pose(name: String) -> void:
	game._render()
	game._render()
	for i in 24:
		await process_frame
	for view in game.views:
		if view.anim:
			view.anim.seek(0.25, true)
			view.anim.pause()
	await capture(name)
