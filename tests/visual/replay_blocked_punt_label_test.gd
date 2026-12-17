extends "res://tests/visual/harness.gd"
## #578: V after a blocked punt the defense runs back names the block and the return, not FUMBLE
## LOST, and it's a highlight. The snap, the block, the scoop and the return run through the sim
## with nothing drawn (main's physics tick is off), and main's recorder captures every tick. Then V
## opens the replay, paused on its last frame. Capture: replay-blocked-punt-label.
const Tick := preload("res://src/sim/tick.gd")

const DT := Tick.DT
const RETURN_YARDS := 8.0

var game
var world

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	game.series.start(0, 30.0)
	await physics_frame
	game.set_physics_process(false)
	world = game.world
	game.series.downs.reset(0, 30.0)
	game.series.downs.down = 4
	game.series._setup_formation()
	check(game.series.call_kick("punt"), "a punt is called")
	var got := {}
	world.event.connect(func(n: String, d: Dictionary) -> void: got[n] = d)
	check(world.snap(), "snapped")
	var punter = world.kicker()
	for i in 120:
		if world.ball.is_held_by(punter.id):
			break
		_step(1)
	check(world.ball.is_held_by(punter.id), "the punter has it")
	var dl = world.find_role(1 - world.offense_team, game.Athlete.Role.DL)
	for a in world.athletes:   # out of the way: only the punter and the blocker play
		if a != punter and a != dl:
			a.position = Vector2(1.0 + a.id * 0.5, world.field.length * 0.5)
			a.velocity = Vector2.ZERO
	dl.position = punter.position + Vector2(0, 1.5)
	check(world.kick(punter.id, Vector2(world.field.width / 2.0, 70.0), 0.8), "punted")
	_step(3)
	check(got.has("kick_blocked"), "and it's blocked")
	punter.position = Vector2(1.0, world.field.length * 0.5 - 4.0)
	for i in 200:   # the blocker scoops it
		if world.ball.state == world.ball.State.HELD:
			break
		dl.position = Vector2(world.ball.position.x, world.ball.position.y)
		_step(1)
	check(world.ball.is_held_by(dl.id) and got.has("recovery"), "the blocker picks it up")
	dl.position.y -= RETURN_YARDS
	check(world.tackle(dl.id), "he dives")   # down where he lands
	_step(60)
	check(got.has("tackle"), "and he's down")

	var yards := int(round(got["recovery"]["at"].y - got["tackle"]["spot"].y))
	var ev := InputEventKey.new()
	ev.keycode = KEY_V
	ev.pressed = true
	game._unhandled_key_input(ev)
	check(game.replay_active, "V opens the replay")
	game.replay.paused = true
	game.replay.time = game.replay.stop_at - 1.0
	game.set_physics_process(true)
	for i in 3:
		await physics_frame
		await process_frame
	game.set_process(false)   # the camera is easing: frame the replay from a fixed spot
	var spot: Vector2 = got["tackle"]["spot"]
	var at := Vector3(spot.x, 0.0, -spot.y)
	game.camera.look_at_from_position(at + Vector3(-6.0, 4.0, 8.0), at + Vector3.UP)
	var shown: String = game.replay_overlay.summary_l.text
	check(shown == "BLOCKED PUNT: PUNT RETURN FOR %d YD" % yards, "the replay names the block and the return: %s" % shown)
	check(not shown.contains("FUMBLE"), "not a fumble")
	check(game.replay.highlights() == [game.replay.plays.size() - 1], "a block is a highlight")
	await capture("replay-blocked-punt-label")
	finish()

func _step(ticks: int) -> void:
	for i in ticks:
		world.step({}, DT)
		game.replay_motion.record()
