extends "res://tests/visual/harness.gd"
## #558: a replayed passer throws. A QB rolling out throws through the real play flow, drawn live
## FRAMES_IN frames into the throw, then the same moment is replayed, paused on that frame. Captures:
## replay-throw-live, replay-throw.

const ThrowPose := preload("res://src/game/throw_pose.gd")
const THROW_CLIP := ThrowPose.THROW_CLIP
const FRAMES_IN := 6   # replay frames after the release: 0.2 s
const SETTLE := 0.5    # s for the clip cross-fade to finish

var game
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
	game.ai.defense_enabled = false
	game.ai.offense_enabled = false
	game.series.start(0)
	game.set_controlled(game.my_id)
	game.input_override = Vector2.ZERO
	cam = Camera3D.new()
	root.add_child(cam)
	await physics_frame
	_key(KEY_SPACE)
	var world = game.world
	var qb = null
	for i in 120:
		qb = world.carrier()
		if qb != null:
			break
		await physics_frame
	check(qb != null, "the QB holds the snap")
	if qb == null:
		finish()
		return
	game.set_controlled(qb.id)
	game.input_override = Vector2(1, -1).normalized()   # rolling out: back and to the right
	for i in 40:
		await physics_frame
	var view = game.views[qb.id]
	var target: Vector2 = qb.position + Vector2(-4.0, 25.0)   # upfield and across
	var want := atan2(-(target - qb.position).x, (target - qb.position).y)
	game.aim_point = target
	game.throw_pass()
	check(world.forward_pass_thrown, "he throws on the run")
	var release: int = game.replay.frames.size()   # the next frame recorded: the ball is out of his hands
	var into: float = float(FRAMES_IN) / game.Replay.FPS
	while view._release_t > ThrowPose.THROW_TIME - into:   # a fixed point of the throw, not a frame count
		await process_frame
	check(view._cur == THROW_CLIP, "live, the throw plays: %s" % view._cur)
	_aim(view)
	await capture("replay-throw-live")
	for i in 60:
		await physics_frame

	var r = game.replay
	r.play_range(release - 15, release + 25, 0.5)
	game.replay_active = true
	await _until(release - 3)
	check(view._cur != THROW_CLIP and view.ball_node == game.ball_view, "before the release he still has the ball: %s" % view._cur)
	await _until(release + FRAMES_IN)
	r.paused = true
	r.time = float(release + FRAMES_IN)
	var t := 0.0
	while t < SETTLE:
		_aim(view)
		await process_frame
		t += maxf(root.get_process_delta_time(), 1.0 / 240.0)
	var pos: float = view.anim.current_animation_position
	check(view._cur == THROW_CLIP, "replayed, the throw plays: %s" % view._cur)
	var want_pos: float = view.anim.get_animation(THROW_CLIP).length * ThrowPose.THROW_FROM + into * ThrowPose.THROW_RATE
	check(absf(pos - want_pos) < 0.005, "at the recorded point of the clip, held while paused (%.3f s, expected %.3f s)" % [pos, want_pos])
	var off := absf(angle_difference(view.rotation.y, want))
	check(off < deg_to_rad(20.0), "he faces the throw (%.0f deg off)" % rad_to_deg(off))
	check(view.ball_node == null and view.pose.weight < 0.01, "his arms let go of the ball: %.2f" % view.pose.weight)
	await capture("replay-throw")
	r.step_frames(-FRAMES_IN - 2)
	for i in 10:
		await physics_frame
		await process_frame
	check(view._cur != THROW_CLIP and view.ball_node == game.ball_view, "stepped back before the release, he has the ball again: %s" % view._cur)
	view.throw_release(target)   # the host's match keeps running: somebody throws live
	check(view._cur != THROW_CLIP and view._release_t == 0.0, "a live throw doesn't animate a replaying view: %s" % view._cur)
	r.step_frames(FRAMES_IN)
	for i in 3:
		await physics_frame
		await process_frame
	game.stop_replay()
	for i in 3:
		await physics_frame
		await process_frame
	check(view._cur != THROW_CLIP and view._release_t == 0.0, "back live, the replayed throw is over: %s" % view._cur)
	finish()

func _until(frame: int) -> void:
	for i in 600:
		await process_frame
		if game.replay.time >= frame:
			return

func _aim(view) -> void:
	cam.global_position = view.global_position + Vector3(4.0, 1.8, 1.5)
	cam.look_at(view.global_position + Vector3.UP * 1.1)
	cam.make_current()

func _key(code: int) -> void:
	var input := InputEventKey.new()
	input.keycode = code
	input.pressed = true
	game._unhandled_key_input(input)
