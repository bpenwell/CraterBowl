extends "res://tests/visual/harness.gd"
## #938: with the bot QB's pass in the air, the local rusher jukes and the Normal bot center still
## mirrors after its delay: the rusher's bar fills toward the blocker (`bot-mirror-in-flight`).

const Driver := preload("res://tests/flow/bot_blocker_mirror_driver.gd")
const Tick := preload("res://src/sim/tick.gd")
const T := preload("res://src/sim/tuning.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	var driver := Driver.new()
	check(driver.setup(game) and driver.throw(game), "the bot center grabs the human rusher and the bot QB throws")
	var camera := Camera3D.new()
	game.add_child(camera)
	var position: Vector2 = driver.blocker.position
	var focus := Vector3(position.x, 1.4, -position.y)
	camera.look_at_from_position(focus + Vector3(2.2, 1.3, -5.8), focus)
	camera.make_current()
	_hold_left(true)
	for tick in 15:
		game._physics_process(Tick.DT)
	_hold_left(false)
	check(game.world.ball.state == game.world.ball.State.IN_FLIGHT and game.world.forward_pass_thrown, "the pass is still in the air")
	check(is_equal_approx(driver.rusher.leverage, T.MIRROR_GAIN), "the bot mirrors the juke mid-flight")
	check(game.line_hud.bars[0].visible and is_equal_approx(game.line_hud.bar_value(0), -T.MIRROR_GAIN),
		"the rusher's bar fills toward the blocker")
	for frame in 12:
		await process_frame
	await capture("bot-mirror-in-flight")
	finish()

func _hold_left(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_A
	event.physical_keycode = KEY_A
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
