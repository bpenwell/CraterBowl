extends "res://tests/visual/harness.gd"
## #559: a saved replay stands the ball on the kickoff tee, and the kickoff clip keeps the empty tee.
const Kicking := preload("res://src/sim/kicking.gd")

const Tick := preload("res://src/sim/tick.gd")
const KickArt := preload("res://src/game/kick_art.gd")
const PATH := "user://test_replay_kickoff_tee.replay"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.opening_kickoff = false
	game.series.start(0, 35.0)
	var world = game.world
	world.setup_kickoff(35.0)
	var kicker = world.kicker()
	var kicker_id: int = kicker.id
	var spot: Vector2 = kicker.position
	var tee_spot := Vector3(spot.x - KickArt.TEE_SIDE, KickArt.TEE_HEIGHT * 0.5, -spot.y - KickArt.TEE_AHEAD)
	for i in Tick.RATE / 10:
		game.replay.capture(world)
	check(world.snap(), "the recording includes a real kickoff")
	for i in 20:
		world.step({}, Tick.DT)
		game.replay.capture(world)
	Kicking.dead(world, "touchback", Vector2(world.field.width * 0.5, world.field.length), {})
	world.setup_formation(45.0)
	for i in 4:
		game.replay.capture(world)
	check(game.replay.save(PATH), "save the full match recording")
	check(game.open_replay(PATH) == "", "open the recording in the saved replay viewer")
	game.replay.paused = true
	DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))

	var camera := Camera3D.new()
	root.add_child(camera)
	camera.fov = 40.0
	camera.look_at_from_position(tee_spot + Vector3(-2.6, 1.45, -3.2), tee_spot + Vector3(0, 0.55, 0))
	camera.make_current()
	await _settle(game)
	var art = game.pres.kick_art
	check(art.tee.visible and art.tee.global_position.is_equal_approx(tee_spot), "saved setup shows the tee at the recorded spot")
	check(game.ball_view.global_transform.is_equal_approx(art.ball_transform()),
		"the held football stands upright on the tee")
	check(game.views[kicker_id].ball_node == null, "the replayed kicker leaves his hands free")
	await capture("replay-kickoff-ball-on-tee")

	check(game.replay.clip_play(0), "open the kickoff clip at the kick")
	game.replay.paused = true
	game.replay.step_frames(3)
	await _settle(game)
	check(art.tee.visible and art.tee.global_position.is_equal_approx(tee_spot), "the empty tee stays at takeoff")
	check(game.ball_view.global_position.distance_to(art.ball_transform().origin) > 0.5, "the ball is in flight")
	await capture("replay-kickoff-empty-tee")

	game.replay.stop_at = -1.0
	game.replay.time = float(game.replay.frames.size() - 1)
	await _settle(game)
	check(not art.tee.visible, "the tee disappears in the next scrimmage")
	game.replay_key(KEY_HOME)
	await _settle(game)
	check(art.tee.visible and game.ball_view.global_transform.is_equal_approx(art.ball_transform()),
		"seeking to the start restores the ball on its tee")
	finish()

func _settle(game) -> void:
	game._render_replay()
	game._render_replay()
	for i in 24:
		await process_frame
