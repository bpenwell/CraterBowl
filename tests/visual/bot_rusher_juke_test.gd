extends "res://tests/visual/harness.gd"
## #839: you are the center holding Grab on a Normal bot rusher. `bot-juke-open`: he jukes on his
## beat, stepping to a side with the mirror window open and the bar still level. `bot-juke-landed`:
## you stood square, the window ran out and the bar fills toward him.

const Driver := preload("res://tests/flow/bot_rusher_juke_driver.gd")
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
	check(driver.setup(game), "you hold Grab on a Normal bot rusher in pass pro")
	var camera := Camera3D.new()
	game.add_child(camera)
	var position: Vector2 = driver.blocker.position
	var focus := Vector3(position.x, 1.4, -position.y - 0.5)
	camera.look_at_from_position(focus + Vector3(2.2, 1.3, -5.8), focus)
	camera.make_current()
	var beat := roundi(T.AI_JUKE_EVERY * Tick.HZ)
	for tick in beat + 3:
		game._physics_process(Tick.DT)
	check(driver.rusher.mirror_t > 0.0 and driver.rusher.mirror_side == driver.side and is_zero_approx(driver.rusher.leverage),
		"the bot jukes on his beat: the window is open, the bar still level")
	for frame in 12:
		await process_frame
	await capture("bot-juke-open")
	for tick in ceili(T.MIRROR_WINDOW / Tick.DT):
		game._physics_process(Tick.DT)
	check(is_equal_approx(driver.rusher.leverage, -T.JUKE_GAIN), "the juke you let through moves the bar his way: %.2f" % driver.rusher.leverage)
	for frame in 12:
		await process_frame
	check(game.line_hud.bars[0].visible and is_equal_approx(game.line_hud.bar_value(0), -T.JUKE_GAIN), "your bar fills toward the rusher")
	await capture("bot-juke-landed")
	Driver.grab(false)
	finish()
