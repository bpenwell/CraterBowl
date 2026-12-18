extends "res://tests/visual/harness.gd"
## #821: isolate the extended catch pose while a receiver holds left click.

const Driver := preload("res://tests/flow/catch_reach_driver.gd")
const Athlete := preload("res://src/sim/athlete.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var receiver: Athlete = Driver.setup(game)
	var throw := InputEventKey.new()
	throw.keycode = KEY_J
	throw.pressed = true
	game._unhandled_key_input(throw)
	check(game.world.forward_pass_thrown, "the passer uses the regular Throw key")
	game.set_controlled(receiver.id)
	var near := Vector3(receiver.position.x, 0.0, -receiver.position.y)
	var cam := Camera3D.new()
	cam.fov = 46.0
	root.add_child(cam)
	cam.global_position = near + Vector3(1.4, 1.7, 4.3)
	cam.look_at(near + Vector3(0.9, 1.12, 0))
	cam.make_current()
	Driver.place_pass(game.world, receiver, 2.4)
	for frame in 20:
		await process_frame
	var view = game.views[receiver.id]
	check(receiver.get("reaching") != true and view.pose.catch_weight < 0.01, "feet set, no held-reach pose")
	await capture("catch-reach-idle")

	Driver.place_pass(game.world, receiver, 2.4)
	Driver.mouse(true)
	for frame in 16:
		await process_frame
	check(receiver.get("reaching") == true and view.pose.catch_reach == 1.0 and view.pose.catch_weight > 0.6,
		"held input raises the hands to full extension")
	await capture("catch-reach-held")

	Driver.place_pass(game.world, receiver, 1.5)
	for frame in 3:
		await process_frame
	check(game.world.ball.is_held_by(receiver.id), "the reaching athlete catches at 1.5 yd")
	Driver.mouse(false)
	finish()
