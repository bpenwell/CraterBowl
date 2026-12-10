extends "res://tests/visual/harness.gd"
## #562: replayed animation runs on the replay's clock and the recorded speed. A sprint stays a
## sprint at half speed, a pause holds every pose, a frame step moves the legs by that step, and
## stepping back doesn't turn the runner around. A diver stays down however long the pause.
## Both are staged on the sim and recorded through replay.capture. Captures: replay-paused-sprint,
## replay-paused-prone.
const Tick := preload("res://src/sim/tick.gd")

const PlayerNode := preload("res://src/game/player.gd")
const ReplayBits := preload("res://src/game/replay_bits.gd")
const T := preload("res://src/sim/tuning.gd")
const SPEED := 9.5   # yd/s: a sprint (over 5 yd/s), but a jog if halved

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
	cam.fov = 45.0
	root.add_child(cam)
	await physics_frame
	world = game.world
	await _sprint_part()
	await _dive_part()
	finish()

## Record `ticks` ticks of `step` (main's physics tick is off); returns the first frame.
func _record(ticks: int, step: Callable) -> int:
	game.set_physics_process(false)
	var r = game.replay
	var start: int = r.frames.size()
	for t in ticks:
		step.call(t)
		r.capture(world, ReplayBits.of(world) if r.frame_due() else PackedInt32Array())   # as main.gd
	return start

func _open(start: int) -> void:
	game.replay.play_range(start, game.replay.frames.size() - 1, 0.5)
	game.replay_active = true
	game.set_physics_process(true)

func _frames(n: int, view) -> void:
	for i in n:
		await physics_frame
		await process_frame
		cam.global_position = view.global_position + Vector3(-4.0, 1.4, 0.0)
		cam.look_at(view.global_position + Vector3.UP * 0.8)
		cam.make_current()

func _sprint_part() -> void:
	var a = world.find_role(0, game.Athlete.Role.WR)
	var from := Vector2(world.field.width * 0.2, world.los_y - 10.0)
	var start := _record(120, func(t: int) -> void:
		a.velocity = Vector2(0.0, SPEED)
		a.position = from + a.velocity * (t / Tick.HZ))
	var view = game.views[a.id]
	a.velocity = Vector2.ZERO   # live he stands still, so only the recording can make him run
	_open(start)
	var clips := {}
	for i in 90:
		await _frames(1, view)
		if i > 10:
			clips[view._cur] = true
	check(clips.keys() == ["Sprint"], "a %.1f yd/s sprint stays a sprint at half speed: %s" % [SPEED, clips.keys()])
	var want: float = clampf(SPEED / 6.8, 0.8, 1.7)
	check(absf(view.anim.speed_scale - want * 0.5) < 0.05, "with its legs at half speed: %.2f (live %.2f)" % [view.anim.speed_scale, want])

	game.replay.paused = true
	await _frames(3, view)
	var held: float = view.anim.current_animation_position
	await _frames(60, view)
	check(view._cur == "Sprint" and is_equal_approx(view.anim.current_animation_position, held),
		"a pause holds the stride: %s, %.3f s then %.3f s" % [view._cur, held, view.anim.current_animation_position])
	await capture("replay-paused-sprint")

	game.replay.step_frames(0)   # onto a whole frame first
	await _frames(3, view)
	var length: float = view.anim.get_animation("Sprint").length
	var before: float = view.anim.current_animation_position
	game.replay.step_frames(1)
	await _frames(3, view)
	var stepped := fposmod(view.anim.current_animation_position - before, length)
	check(absf(stepped - want / game.Replay.FPS) < 0.01, "a frame step moves the legs by that step: %.3f s (expected %.3f s)" % [stepped, want / game.Replay.FPS])
	for i in 8:
		game.replay.step_frames(-1)
		await _frames(3, view)
	var off := absf(angle_difference(view.rotation.y, 0.0))   # 0 = upfield, the way he ran
	check(off < deg_to_rad(10.0), "stepping back doesn't turn him around: %.0f deg off" % rad_to_deg(off))
	check(view._cur == "Sprint", "and he's still sprinting: %s" % view._cur)
	game.stop_replay()
	await _frames(40, view)
	check(view._cur == "Idle" and is_equal_approx(view.anim.speed_scale, 1.0),
		"back live, he stands and his clip runs at live speed: %s at %.2f" % [view._cur, view.anim.speed_scale])

func _dive_part() -> void:
	var a = world.find_role(0, game.Athlete.Role.RB)
	var at := Vector2(world.field.width * 0.35, world.los_y - 14.0)
	var dive_ticks := 20
	var lie_ticks := int(T.DIVE_RECOVER * Tick.HZ)
	var start := _record(20 + dive_ticks + lie_ticks, func(t: int) -> void:
		a.position = at
		a.dive_t = 0.1 if t >= 20 and t < 20 + dive_ticks else 0.0
		a.recover_t = 0.5 if t >= 20 + dive_ticks else 0.0)
	a.dive_t = 0.0
	a.recover_t = 0.0
	var view = game.views[a.id]
	_open(start)
	game.replay.paused = true
	var r = game.replay
	var dive := start
	while int(r.frames[dive][r.HEADER + a.id * r.PER_ATHLETE + 2]) & r.F_DIVING == 0:
		dive += 1
	var down := dive
	while int(r.frames[down][r.HEADER + a.id * r.PER_ATHLETE + 2]) & r.F_GROUNDED == 0:
		down += 1

	r.time = dive + 6.0   # straight into the dive
	await _frames(20, view)
	var want: float = 6.0 / r.FPS * PlayerNode.DIVE_RATE
	check(view._cur == PlayerNode.DIVE_CLIP and absf(view.anim.current_animation_position - want) < 0.01,
		"a seek into the dive shows that point of it: %s at %.3f s (expected %.3f s)" % [view._cur, view.anim.current_animation_position, want])
	r.time = down + 6.0   # straight onto the turf, with no dive played before it
	await _frames(120, view)   # 2 s: longer than the whole time down
	check(view._cur == PlayerNode.PRONE_CLIP, "he stays down however long the pause: %s" % view._cur)
	await capture("replay-paused-prone")
	r.time = float(r.frames.size() - 2)   # the end of his time down
	await _frames(20, view)
	check(view._cur == PlayerNode.GETUP_CLIP, "a seek to the end of it shows him pushing up: %s" % view._cur)
	game.replay_viewer = true   # a saved replay stays on its last frame instead of closing
	r.time = float(down + 6)
	await _frames(10, view)
	r.paused = false
	r.time = float(r.frames.size() - 1)
	await _frames(2, view)
	check(r.ended() and view.replay_held, "the end of a replay holds like a pause")
	game.stop_replay()
