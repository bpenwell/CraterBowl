extends "res://tests/visual/harness.gd"
## #557: a replayed carrier holds the ball in his hands exactly as live, and a replayed pass
## points along its flight. Each hold is drawn live first, then recorded through replay.capture;
## the live ball then moves away, so only the recording can put it in his hands. Poses settle
## and the replay is paused before each capture, so the shots don't depend on frame timing.
const Tick := preload("res://src/sim/tick.gd")

const PlayerNode := preload("res://src/game/player.gd")
const ReplayBits := preload("res://src/game/replay_bits.gd")
const Ball := preload("res://src/sim/ball.gd")
const T := preload("res://src/sim/tuning.gd")
const SETTLE := 0.75   # s for the pose blends (CARRY_K = 14/s) to finish
const MATCH := 0.05    # m a replayed ball may sit from where live drew it

var game
var world
var cam: Camera3D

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
	cam = Camera3D.new()
	cam.fov = 40.0
	root.add_child(cam)
	await physics_frame
	world = game.world
	await _hold_part("carry", world.find_role(0, game.Athlete.Role.RB), false, 0.15)
	await _hold_part("passer", world.find_role(0, game.Athlete.Role.QB), true, 0.3)
	await _flight_part()
	finish()

func _aim(at: Vector3, offset: Vector3) -> void:
	cam.global_position = at + offset
	cam.look_at(at)
	cam.make_current()

func _settle(at: Vector3, offset: Vector3) -> void:
	var t := 0.0
	while t < SETTLE:
		_aim(at, offset)
		await process_frame
		t += maxf(root.get_process_delta_time(), 1.0 / 240.0)

## Record `ticks` ticks (main's physics tick is off) and open them as a clip, paused at `frame`.
func _record(ticks: int, frame: int, step := Callable()) -> void:
	var r = game.replay
	var start: int = r.frames.size()
	for t in ticks:
		if step.is_valid():
			step.call(t)
		r.capture(world, ReplayBits.of(world) if r.frame_due() else PackedInt32Array())   # as main.gd
	r.play_range(start, r.frames.size() - 1)
	r.paused = true
	r.time = float(start + frame)

func _start_replay() -> void:
	game.replay_active = true
	game.set_physics_process(true)

func _end_replay() -> void:
	game.stop_replay()
	for n in 2:
		await physics_frame
		await process_frame

func _hold_part(label: String, a, two_hand: bool, x: float) -> void:
	game.set_physics_process(false)
	var keep_phase = world.phase
	var keep_holder: int = world.ball.holder_id
	a.position = Vector2(world.field.width * x, world.los_y - 12.0)   # clear of the others, behind the line
	a.velocity = Vector2.ZERO
	a.facing = Vector2(0.0, 1.0)
	world.phase = game.World.Phase.LIVE
	world.ball.hold(a.id)
	world.ball.position = Vector3(a.position.x, a.position.y, T.BALL_CARRY_HEIGHT)
	game._render()
	game._render()   # no interpolation left between the old spot and this one
	var view = game.views[a.id]
	var mid: Vector3 = view.target_position() + Vector3.UP * 1.1
	var offset := Vector3(1.6, 0.4, -2.2)
	await _settle(mid, offset)
	await RenderingServer.frame_post_draw   # the ball is pinned to the hand after the skeleton updates
	var live: Vector3 = game.ball_view.global_position - view.global_position
	check(view.pose.weight > 0.9 and view.pose.two_hand == two_hand, "%s: live hold is on" % label)
	await capture("replay-%s-live" % label)

	_record(20, 5)
	world.ball.hold(keep_holder if keep_holder != a.id else world.find_role(0, game.Athlete.Role.WR).id)   # live, somebody else has it
	world.phase = keep_phase
	_start_replay()
	await _settle(mid, offset)
	await RenderingServer.frame_post_draw
	var shown: Vector3 = game.ball_view.global_position - view.global_position
	check(view.ball_node == game.ball_view, "%s: the replayed carrier has the ball" % label)
	check(view.pose.weight > 0.9 and view.pose.two_hand == two_hand,
		"%s: with the live hold (weight %.2f, two hands %s)" % [label, view.pose.weight, view.pose.two_hand])
	check(shown.distance_to(live) < MATCH, "%s: the ball sits where live drew it: %.3f m off" % [label, shown.distance_to(live)])
	await capture("replay-%s" % label)
	await _end_replay()
	check(view.ball_node == null, "%s: back live, he lets go" % label)

func _flight_part() -> void:
	game.set_physics_process(false)
	var from := Vector3(world.field.width * 0.5, world.los_y - 5.0, 2.0)
	var vel := Vector3(6.0, 18.0, 4.0)
	var keep = world.ball.state
	var keep_holder: int = world.ball.holder_id
	_record(60, 0, func(t: int) -> void:
		world.ball.state = Ball.State.IN_FLIGHT
		world.ball.holder_id = -1
		world.ball.position = from + vel * (t / Tick.HZ))
	world.ball.state = keep
	world.ball.holder_id = keep_holder
	game.replay.paused = false
	_start_replay()
	var at: float = game.replay.clip_start + 20.0
	for n in 600:
		await process_frame
		if game.replay.time >= at:
			break
	game.replay.paused = true
	game.replay.time = at
	for n in 2:
		await physics_frame
		await process_frame
	var bv: Node3D = game.ball_view
	_aim(bv.global_position - Vector3(vel.x, vel.z, -vel.y) * 0.06, Vector3(7.0, 1.5, 0.0))
	await process_frame
	var dir := Vector3(vel.x, vel.z, -vel.y).normalized()
	check((-bv.global_basis.z).dot(dir) > 0.99, "the replayed pass points along its flight: %.3f" % (-bv.global_basis.z).dot(dir))
	check(game.pres.trail_pts.size() > 5, "and trails: %d points" % game.pres.trail_pts.size())
	check(not game.pres.landing.visible, "no live landing marker in a replay")
	var basis := bv.global_basis
	var trail: int = game.pres.trail_pts.size()
	for n in 10:
		await process_frame
	check(bv.global_basis.is_equal_approx(basis) and game.pres.trail_pts.size() == trail, "paused: no spin, and the trail stays")
	var off := 0.0
	for p in game.pres.trail_pts:   # every point on the flight line behind the ball
		off = maxf(off, p.distance_to(bv.global_position - dir * p.distance_to(bv.global_position)))
	check(off < 0.02, "the trail runs back along the flight from the ball: %.3f m off" % off)
	await capture("replay-pass-flight")
	await _end_replay()
	check(game.pres.trail_pts.is_empty(), "back live, the replayed trail is gone")
