extends "res://tests/visual/harness.gd"
## #564: V after a normal kickoff return shows it as a return, not a TURNOVER highlight. The kickoff,
## catch and dive run through the sim with nothing drawn (main's physics tick is off), and main's
## recorder captures every tick. Then V opens the replay, paused on a fixed frame. Capture:
## replay-kick-return-label.
const Tick := preload("res://src/sim/tick.gd")

const Passing := preload("res://src/sim/passing.gd")
const DT := Tick.DT
const RETURN_YARDS := 32.0   # over BIG_PLAY_YARDS, so length alone would have made a highlight

var game
var world

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	game.toss_seed = 0
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.auto_replay = false
	game.series.start_match(0, false)
	game.series.tick(game.series.TOSS_REVEAL)   # #950: land the coin first; picks wait for it
	game.series.choose_toss(game.series.toss_winner, "receive")   # #129: skip the coin-toss cutscene
	await physics_frame
	game.set_physics_process(false)
	world = game.world
	var caught := [Vector2.ZERO]
	var spot := [Vector2.ZERO]
	world.event.connect(func(n: String, d: Dictionary) -> void:
		if n == "kick_catch":
			caught[0] = d["at"]
		elif n == "tackle":
			spot[0] = d["spot"])
	check(world.kick(world.kicker().id, Vector2(world.field.width / 2.0, 85.0), 0.75), "the kickoff is away")
	var returner = world.returner()
	for a in world.athletes:   # out of the way: only the returner plays
		if a != returner:
			a.position = Vector2(1.0 + a.id * 0.5, world.field.length * 0.5)
			a.velocity = Vector2.ZERO
	returner.position = Passing.ground_landing(world.ball.position, world.ball.velocity, world.gravity())
	_step(300)
	check(world.ball.is_held_by(returner.id), "the returner fields it")
	returner.position = Vector2(20.0, caught[0].y - RETURN_YARDS)
	check(world.tackle(returner.id), "he dives")   # down where he lands: a tackler could strip the ball
	_step(60)
	check(world.phase == game.World.Phase.DEAD and spot[0] != Vector2.ZERO, "and he's down")

	var yards := int(round(caught[0].y - spot[0].y))
	check(yards >= 25, "after a long return: %d yd" % yards)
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
	var at := Vector3(spot[0].x, 0.0, -spot[0].y)
	game.camera.look_at_from_position(at + Vector3(-6.0, 4.0, 8.0), at + Vector3.UP)
	var shown: String = game.replay_overlay.summary_l.text
	check(shown == "KICKOFF RETURN FOR %d YD" % yards, "the replay names the return: %s" % shown)
	check(game.replay.highlights().is_empty(), "and it isn't a highlight")
	await capture("replay-kick-return-label")
	finish()

func _step(ticks: int) -> void:
	for i in ticks:
		world.step({}, DT)
		game.replay_motion.record()
