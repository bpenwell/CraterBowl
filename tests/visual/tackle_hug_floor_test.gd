extends "res://tests/visual/harness.gd"
## #487: measure both drawn wrists as the real tackle ragdoll settles. The ball
## stays on the chest hug socket while the arm that touches turf is corrected.
const Tick := preload("res://src/sim/tick.gd")

const MIN_WRIST := 0.02  # the planted hand's 0.025 m floor, with 5 mm tolerance
const MAX_HUG_GAP := 0.02
const LANDING_TIME := 0.72

var _samples := 0
var _lowest := INF
var _hug_gap := 0.0
var _lower_wrist := Vector3.ZERO
var _pinned_ball := Transform3D.IDENTITY

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	root.add_child(game)
	current_scene = game
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	game.set_controlled(game.my_id)
	await _frames(5)
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	game._unhandled_key_input(key)
	await _frames(30)
	var w = game.world
	var c = w.carrier()
	check(c != null and c.team == 0, "Space sends the snap to the QB")
	if c == null:
		finish()
		return
	var lb = w.find_role(1, game.Athlete.Role.LB)
	for i in 5:
		c.position = Vector2(w.field.width * 0.5, 44.0 + (i + 1) * game.T.RUN_SPEED * Tick.DT)
		c.velocity = Vector2(0.0, game.T.RUN_SPEED)
		c.facing = Vector2(0.0, 1.0)
		c.last_sprinting = false
		lb.position = c.position + Vector2(0.0, 1.1)
		lb.facing = Vector2(0.0, -1.0)
		await physics_frame
	var view = game.views[c.id]
	var sk: Skeleton3D = view._skel
	var read := _sample.bind(view, sk, game.ball_view)
	sk.skeleton_updated.connect(read)
	check(w.tackle(lb.id), "the linebacker dives into the runner")
	var shot := false
	for i in 90:
		await process_frame
		if not view.is_falling():
			continue
		if view.fall.rising():
			break
		if not shot and view.fall.t >= LANDING_TIME:
			shot = true
			await _capture_landing(game, view)
	sk.skeleton_updated.disconnect(read)
	check(w.phase == w.Phase.DEAD and game.last_whistle == "TACKLE", "dead-ball tackle keeps its ruling")
	check(shot and _samples >= 30, "sampled the fall before the rise (%d skeleton frames)" % _samples)
	check(_lowest >= MIN_WRIST, "minimum wrist clearance %.3f m (want %.3f m)" % [_lowest, MIN_WRIST])
	check(_hug_gap < MAX_HUG_GAP, "the ball stays pinned to the hug socket (max gap %.3f m)" % _hug_gap)
	finish()

func _sample(view, sk: Skeleton3D, ball: Node3D) -> void:
	if not view.is_falling() or view.fall.holding() or view.fall.rising() or view.ball_node != ball:
		return
	var low := Vector3.INF
	for hand in ["hand_l", "hand_r"]:
		var wrist := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(hand)).origin
		if wrist.y < low.y:
			low = wrist
	_lower_wrist = low
	_lowest = minf(_lowest, low.y)
	var hug = view.pose.secure_ball(sk)
	if hug != null:
		var center: Vector3 = sk.global_transform * hug.origin
		_pinned_ball = ball.global_transform
		_hug_gap = maxf(_hug_gap, ball.global_position.distance_to(center))
		_samples += 1

func _capture_landing(game, view) -> void:
	paused = true
	game.ball_view.global_transform = _pinned_ball   # preserve the last rendered socket while paused
	game.pres.impact_dust.visible = false
	for other in game.views:
		other.visible = other == view
	var cam := Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)
	var at: Vector3 = view.ground_position()
	var outward := Vector3(_lower_wrist.x - at.x, 0.0, _lower_wrist.z - at.z).normalized()
	var target := Vector3(_lower_wrist.x, 0.18, _lower_wrist.z)
	cam.look_at_from_position(target + outward * 2.2 + outward.cross(Vector3.UP) * 0.8 + Vector3.UP * 0.22, target)
	cam.make_current()
	await capture("tackle-hug-at-turf")
	for other in game.views:
		other.visible = true
	paused = false

func _frames(n: int) -> void:
	for i in n:
		await physics_frame
