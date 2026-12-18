extends "res://tests/visual/harness.gd"
## #838: the local rusher's leverage bar before and after a Normal bot center mirrors a juke.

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
	check(driver.setup(game), "the bot center grabs the human rusher")
	var camera := Camera3D.new()
	game.add_child(camera)
	var position: Vector2 = driver.blocker.position
	var focus := Vector3(position.x, 1.4, -position.y)
	camera.look_at_from_position(focus + Vector3(2.2, 1.3, -5.8), focus)
	camera.make_current()
	_hold_left(true)
	game._physics_process(Tick.DT)
	check(driver.rusher.mirror_t > 0.0 and is_zero_approx(driver.rusher.leverage),
		"the bot has not yet responded to the real movement input")
	for frame in 12:
		await process_frame
	await capture("bot-mirror-pending")
	for tick in 14:
		game._physics_process(Tick.DT)
	_hold_left(false)
	check(is_equal_approx(driver.rusher.leverage, T.MIRROR_GAIN), "the bot gains leverage after the delay")
	check(game.line_hud.bars[0].visible and is_equal_approx(game.line_hud.bar_value(0), -T.MIRROR_GAIN),
		"the rusher's bar fills toward the blocker")
	for frame in 12:
		await process_frame
	await capture("bot-mirror-landed")
	finish()

func _hold_left(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_A
	event.physical_keycode = KEY_A
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
