extends "res://tests/visual/harness.gd"
## #436: a carrier who dives across the goal line gets up during the dead ball. The sim held
## the dead ball's holder with his dive timer frozen, so he lay in the dive until the next play.
const Tick := preload("res://src/sim/tick.gd")

const T := preload("res://src/sim/tuning.gd")

var game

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
	qb.position = Vector2(26.0, world.field.length - 1.5)
	qb.facing = Vector2(0, 1)
	_key(KEY_F)
	var scored := false
	for i in 60:
		await physics_frame
		if world.phase == world.Phase.DEAD:
			scored = true
			break
	check(scored and (qb.is_diving() or qb.is_grounded()), "touchdown, down in the end zone")
	var spot: Vector2 = qb.position
	var up_at := -1
	for i in 150:   # the dive and the time down run out during the dead ball
		await physics_frame
		if not qb.is_diving() and not qb.is_grounded():
			up_at = i
			break
	check(up_at >= 0 and up_at <= roundi((T.DIVE_TIME + T.DIVE_RECOVER) * Tick.HZ) + 2, "up during the dead ball (%d ticks)" % up_at)
	check(qb.position == spot, "held at the spot")
	for i in 20:   # the view finishes its get-up clip
		await physics_frame
	var view = game.views[qb.id]
	check(not view._cur.begins_with("u2/Slide"), "the view is up too (%s)" % view._cur)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.global_position = view.global_position + Vector3(4.0, 1.6, 0.0)
	cam.look_at(view.global_position + Vector3.UP * 0.9)
	cam.make_current()
	await capture("dive-td-up")
	finish()

func _key(code: int) -> void:
	var input := InputEventKey.new()
	input.keycode = code
	input.pressed = true
	game._unhandled_key_input(input)
