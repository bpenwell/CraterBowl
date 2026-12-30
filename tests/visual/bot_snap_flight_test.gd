extends "res://tests/visual/harness.gd"
## #939: bots play the snap's flight. 7v7 Verticals v Cover 1, bots on both teams through AI.think
## from the snap with main's physics tick off, one tick per drawn frame (fixed fps: same pixels run
## to run). Capture: bot-snap-flight (side view of the line AT ticks after the snap, the ball still
## in the air: the DL out of their stance going at the QB, the C/OL stepping up to meet them). On
## main every one of them still stood in his stance until the QB caught it.
const Tick := preload("res://src/sim/tick.gd")

const DT := Tick.DT
const AT := 16   # ticks after the snap: 0.27 s of SNAP_TIME's 0.35 s

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	game.series.start(0, 30.0)
	await physics_frame
	await process_frame
	game.set_physics_process(false)
	var world = game.world
	check(world.call_play("Verticals") and world.call_defense("cover_1"), "Verticals v Cover 1 called")
	check(world.snap(), "snapped")
	var R = game.Athlete.Role
	var qb = world.find_role(world.offense_team, R.QB)
	var line: Array = world.athletes.filter(func(a): return a.role in [R.DL, R.C, R.OL])
	var start := {}
	for a in line:
		start[a.id] = a.position
	for i in AT:
		world.step(game.ai.think(world, []), DT)
		game._render()
		await process_frame
	check(world.snap_in_flight(), "the snap is still in the air")
	for a in line:
		check(a.position.distance_to(start[a.id]) > 0.1, "%s %d is off his spot (%.2f yd)" % [R.keys()[a.role], a.id, a.position.distance_to(start[a.id])])
	var dl = world.find_role(1 - world.offense_team, R.DL)
	check(dl.position.distance_to(qb.position) < start[dl.id].distance_to(qb.position), "the DL is closer to the QB than at the snap")
	game.set_process(false)
	var at: Vector2 = (qb.position + dl.position) / 2.0
	var at3 := Vector3(at.x, 0.0, -at.y)
	game.camera.look_at_from_position(at3 + Vector3(-9.0, 3.0, 1.5), at3 + Vector3(0.0, 0.8, 0.0))
	await capture("bot-snap-flight")
	finish()
