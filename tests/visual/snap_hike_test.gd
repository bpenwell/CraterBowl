extends "res://tests/visual/harness.gd"
## #470: a 7v7 center hikes from the drawn palm, follows through, and the QB takes
## the ball at the unchanged sim tick. Manually advance the sim to fix capture times.
const Tick := preload("res://src/sim/tick.gd")

const DT := Tick.DT

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.opening_kickoff = false
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.series.huddles = false
	game.series.start(0, 40.0)
	game.set_controlled(game.my_id)
	game.play_picker_open = false
	game._render()
	var w = game.world
	var c = w.find_role(0, game.Athlete.Role.C)
	var qb = w.find_role(0, game.Athlete.Role.QB)
	var center = game.views[c.id]
	var sk: Skeleton3D = center._skel
	var back: Vector3 = (game.views[qb.id].global_position - center.global_position).normalized()
	var cam := Camera3D.new()
	cam.fov = 44.0
	root.add_child(cam)
	cam.global_position = center.global_position + Vector3(4.25, 1.55, 2.3)
	cam.look_at(center.global_position + back * 0.9 + Vector3.UP * 0.85)
	cam.make_current()
	var arm_reach := [Vector2.ZERO]
	var sample := func() -> void:
		var r := _wrist_reach(sk, "r", back)
		var l := _wrist_reach(sk, "l", back)
		arm_reach[0] = Vector2(r, l)
	center.pose.modification_processed.connect(sample)
	for i in 28:
		await process_frame
	var from: Vector3 = center.ball_transform().origin
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	game._unhandled_key_input(key)
	check(w.snap_in_flight(), "Space starts the scrimmage snap")
	w.step({}, DT)
	game._render()
	await capture("snap-hike-release")
	var first: Vector3 = game.ball_view.global_position
	check(first.distance_to(from) < 0.4, "first flight frame stays near hand (%.2f yd)" % first.distance_to(from))
	for i in 5:
		w.step({}, DT)
		game._render()
		await process_frame
	await capture("snap-hike-follow-through")
	var mid: Vector3 = game.ball_view.global_position
	check((mid - first).dot(back) > 0.2, "drawn ball moves back toward the quarterback")
	var reach: Vector2 = arm_reach[0]
	check(minf(reach.x, reach.y) > 0.2, "both wrists follow through behind their shoulders (%.2f, %.2f yd)" % [reach.x, reach.y])
	center.pose.modification_processed.disconnect(sample)
	for i in 22:
		w.step({}, DT)
		game._render()
		await process_frame
	check(w.ball.is_held_by(qb.id) and game.views[qb.id].ball_node == game.ball_view, "the QB takes the snap into his hands")
	finish()

func _wrist_reach(sk: Skeleton3D, side: String, back: Vector3) -> float:
	var wrist := sk.get_bone_global_pose(sk.find_bone("hand_" + side)).origin
	var shoulder := sk.get_bone_global_pose(sk.find_bone("upperarm_" + side)).origin
	return (sk.global_basis * (wrist - shoulder)).dot(back)
