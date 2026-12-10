extends "res://tests/visual/harness.gd"
## #611: measure the visible football mesh while the QB takes a tackle and gets up.
const Tick := preload("res://src/sim/tick.gd")

const Football := preload("res://src/game/art/football.gd")
const Pose := preload("res://src/game/art/athlete_pose.gd")

var _vertices: PackedVector3Array
var _lowest := INF
var _max_wrist_gap := 0.0
var _fall_samples := 0
var _rise_samples := 0
var _ground_contact := false
var _sampled_ball := Transform3D.IDENTITY

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_vertices = Football.mesh().surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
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
	_key(game, KEY_SPACE)
	await _frames(30)
	var w = game.world
	var carrier = w.carrier()
	check(carrier != null and carrier.team == 0, "Space snaps to the quarterback")
	if carrier == null:
		finish()
		return
	var defender = w.find_role(1, game.Athlete.Role.LB)
	game.set_controlled(defender.id)
	for i in 5:
		carrier.position = Vector2(w.field.width * 0.5, 44.0 + (i + 1) * game.T.RUN_SPEED * Tick.DT)
		carrier.velocity = Vector2(0.0, game.T.RUN_SPEED)
		carrier.facing = Vector2(0.0, 1.0)
		carrier.last_sprinting = false
		defender.position = carrier.position + Vector2(0.0, 1.1)
		defender.facing = Vector2(0.0, -1.0)
		await physics_frame
	var view = game.views[carrier.id]
	var sk: Skeleton3D = view._skel
	var read := _sample.bind(view, sk, game.ball_view)
	sk.skeleton_updated.connect(read)
	_key(game, KEY_F)
	var landed := false
	var rose := false
	for i in 180:
		await process_frame
		if not view.is_falling():
			if rose:
				break
			continue
		if not landed and _ground_contact:
			landed = true
			await _capture_tackle(game, view, "tackle-ball-above-turf")
		if not rose and view.fall.rise_k() >= 0.4:
			rose = true
			await _capture_tackle(game, view, "tackle-ball-on-rise")
	sk.skeleton_updated.disconnect(read)
	check(w.phase == w.Phase.DEAD and game.last_whistle == "TACKLE", "F produces a dead-ball tackle")
	check(landed and rose and _fall_samples >= 30 and _rise_samples >= 30,
		"sampled the carrier on the turf and through the rise (%d fall, %d rise)" % [_fall_samples, _rise_samples])
	check(_lowest >= -0.002, "entire football mesh above turf (lowest %.3f m)" % _lowest)
	check(_max_wrist_gap < 0.21, "both wrists stay near the secured ball (max %.3f m)" % _max_wrist_gap)
	finish()

func _sample(view, sk: Skeleton3D, ball: Node3D) -> void:
	if not view.is_falling() or view.fall.holding() or view.ball_node != ball:
		return
	_sampled_ball = ball.global_transform
	_lowest = minf(_lowest, _bottom(_sampled_ball))
	if not _ground_contact and not view.fall.rising():
		var chest := sk.get_bone_global_pose(sk.find_bone("spine_03"))
		var raw := sk.global_transform * chest * Transform3D(Basis.IDENTITY, Pose.SECURE_BALL)
		raw.basis = raw.basis.orthonormalized()
		# Match the captured fall on both builds by the uncorrected socket.
		_ground_contact = _bottom(raw) < -0.03
	if view.pose.secure >= 0.95:
		for hand in ["hand_l", "hand_r"]:
			var wrist := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(hand)).origin
			_max_wrist_gap = maxf(_max_wrist_gap, wrist.distance_to(_sampled_ball.origin))
	if view.fall.rising():
		_rise_samples += 1
	else:
		_fall_samples += 1

func _bottom(ball: Transform3D) -> float:
	var bottom := INF
	for vertex in _vertices:
		bottom = minf(bottom, (ball * vertex).y)
	return bottom

func _capture_tackle(game, view, name: String) -> void:
	paused = true
	game.ball_view.global_transform = _sampled_ball
	game.pres.impact_dust.visible = false
	for other in game.views:
		other.visible = other == view
	var camera := Camera3D.new()
	camera.fov = 45.0
	root.add_child(camera)
	var target: Vector3 = game.ball_view.global_position
	target.y = maxf(target.y, 0.18)
	var outward: Vector3 = target - view.ground_position()
	outward.y = 0.0
	outward = outward.normalized() if outward.length_squared() > 0.001 else Vector3.RIGHT
	camera.look_at_from_position(target + outward * 2.1 + outward.cross(Vector3.UP) * 0.7 + Vector3.UP * 0.6, target)
	camera.make_current()
	await capture(name)
	camera.queue_free()
	game.camera.make_current()
	for other in game.views:
		other.visible = true
	paused = false

func _key(game, code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	game._unhandled_key_input(key)

func _frames(n: int) -> void:
	for i in n:
		await physics_frame
