extends "res://tests/visual/harness.gd"
## #565: V after a field goal shows its result, and the clip ends at the whistle. The snap, the kick
## and 2 s of dead ball run through the sim with nothing drawn (main's physics tick is off), and
## main's recorder captures every tick. Then V opens the replay, paused on its last frame. Capture:
## replay-field-goal-label.
## #673: that last frame is the ball crossing the plane the sim judged it on, and the drawn crossbar
## and uprights stand in that plane, so the capture shows the ball over the bar between the uprights
## (the art used to stand 3.1 m further out).
const Tick := preload("res://src/sim/tick.gd")

const T := preload("res://src/sim/tuning.gd")
const DT := Tick.DT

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
	game.series.start(0, 80.0)
	await physics_frame
	game.set_physics_process(false)
	world = game.world
	game.series.downs.reset(0, 80.0)
	game.series.downs.down = 4
	game.series._setup_formation()
	check(game.series.call_kick("fg"), "a field goal is called")
	for a in world.athletes:   # no rush and no block: only the snapper and the kicker matter
		if a.team != world.offense_team:
			a.position = Vector2(1.0, world.field.length * 0.5 + a.id)
	check(world.snap(), "snapped")
	var kicker = world.kicker()
	for i in 120:
		if world.ball.is_held_by(kicker.id):
			break
		_step(1)
	check(world.ball.is_held_by(kicker.id), "the kicker has it")
	var distance: float = world.field.posts_y() - kicker.position.y
	var power: float = game.World.kick_power_for("fg", distance + 6.0, T.CROSSBAR_HEIGHT + 2.0, world.gravity())
	var good := [false]
	var whistle := [-1]   # the last frame recorded before the whistle
	world.event.connect(func(n: String, d: Dictionary) -> void:
		if n == "field_goal":
			good[0] = d["good"]
			whistle[0] = game.replay.frames.size())
	check(world.kick(kicker.id, Vector2(world.field.width / 2.0, world.field.posts_y()), power), "kicked")
	for i in 300:
		if world.phase == game.World.Phase.DEAD:
			break
		_step(1)
	check(good[0], "it's good")
	_step(120)   # 2 s of dead ball, which used to be in the clip

	var ev := InputEventKey.new()
	ev.keycode = KEY_V
	ev.pressed = true
	game._unhandled_key_input(ev)
	check(game.replay_active, "V opens the replay")
	check(int(game.replay.stop_at) == whistle[0], "the clip ends at the whistle: frame %d (whistle %d of %d)" % [
		int(game.replay.stop_at), whistle[0], game.replay.frames.size()])
	game.replay.paused = true
	game.replay.time = game.replay.stop_at
	game.set_physics_process(true)
	for i in 3:
		await physics_frame
		await process_frame
	game.set_process(false)   # the camera is easing: frame the posts from a fixed spot
	var posts := Vector3(world.field.width / 2.0, 0.0, -world.field.posts_y())
	game.camera.look_at_from_position(posts + Vector3(0.0, 6.0, 26.0), posts + Vector3.UP * 5.0)
	var gp: Node3D = game.field_root.get_node("Goalpost1")
	var bar: Vector3 = (gp.get_node("Crossbar") as Node3D).global_position
	check(absf(bar.z + world.field.posts_y()) < 0.03, "the drawn crossbar stands on the judged plane: z %.2f, posts_y %.2f" % [bar.z, world.field.posts_y()])
	var ball: Vector3 = game.ball_view.global_position
	check(absf(ball.z - bar.z) < 1.0 and ball.y > bar.y and absf(ball.x - bar.x) < world.field.upright_span() / 2.0,
		"the replayed ball is over the drawn crossbar between the uprights: ball %s, crossbar %s" % [ball, bar])
	var shown: String = game.replay_overlay.summary_l.text
	check(shown == "KICK GOOD FROM %d YD" % int(round(distance)), "the replay shows the result: %s" % shown)
	check(game.replay.highlights().is_empty(), "and it isn't a highlight")
	await capture("replay-field-goal-label")
	finish()

func _step(ticks: int) -> void:
	for i in ticks:
		world.step({}, DT)
		game.replay_motion.record()
