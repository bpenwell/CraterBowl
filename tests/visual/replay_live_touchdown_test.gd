extends "res://tests/visual/harness.gd"
## #567: the host pauses an instant replay and the live match scores a touchdown under it. The capture is the paused
## replay: no TOUCHDOWN banner, and the carrier glow under the replayed QB (the live scorer is in the end zone).

const Tick := preload("res://src/sim/tick.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.opening_kickoff = false
	game.configure(3)
	game.auto_next = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.pov_enabled = false
	game._host_game(PortPick.free_port(30000, 49999), {"no_lobby": true})
	check(game.is_server(), "match is hosted")
	if not game.is_server():
		finish()
		return
	game.series.start(0, 40.0)
	_key(game, KEY_SPACE)
	_ticks(game, 24)
	var world = game.world
	var qb = world.carrier()
	check(qb != null and world.phase == world.Phase.LIVE, "the host QB has the snap")
	if qb == null:
		finish()
		return
	qb.position.x = -0.5   # out of bounds: the play to replay
	_ticks(game, 2)
	_key(game, KEY_V)
	_key(game, KEY_SPACE)
	for i in 5:
		_key(game, KEY_PERIOD)
	check(game.replay_active and game.replay.paused and game.replay.ball_state().holder_id == qb.id,
		"paused on the replayed QB holding the ball")
	game.next_play()
	check(world.snap(), "the next down starts under the replay")
	game.set_controlled(world.find_role(0, game.Athlete.Role.WR).id)   # the glow skips your own player
	var whistles: int = game.sfx.played.get("whistle", 0)
	var fireworks := _fireworks(game)
	world.carrier().position.y = world.field.goal_line_b() + 2.0
	_ticks(game, 2)
	for i in 2:
		await process_frame   # emitted before _process: the second wait follows a drawn frame
	check(world.phase == world.Phase.DEAD and game.last_whistle == "TOUCHDOWN", "the live touchdown is ruled under the replay")
	check(game.replay_active and not game.pres.overlay.banner.visible, "no TOUCHDOWN banner over the replay")
	check(game.get_node("Juice").shake == 0.0 and _fireworks(game) == fireworks, "no shake or fireworks over the replay")
	check(game.sfx.played.get("whistle", 0) == whistles, "no whistle over the replay")
	var glow: Vector3 = game.pres.carrier_glow.position
	var held: Vector3 = game.views[qb.id].global_position
	check(game.pres.carrier_glow.visible and Vector2(glow.x, glow.z).distance_to(Vector2(held.x, held.z)) < 0.01,
		"the carrier glow is under the replayed QB")
	game.set_process(false)   # settle the broadcast replay camera on its pose
	var pose: Array = game.replay_camera_pose()
	game.camera.fov = pose[2]
	game.camera.look_at_from_position(pose[0], pose[1])
	await capture("replay-live-touchdown")
	game.net.peer.close()
	finish()

func _fireworks(game) -> int:
	return game.pres.get_children().filter(func(c): return c is CPUParticles3D).size()

func _ticks(game, count: int) -> void:
	for i in count:
		game._physics_process(Tick.DT)

func _key(game, code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
