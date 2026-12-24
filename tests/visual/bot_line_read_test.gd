extends "res://tests/visual/harness.gd"
## #840: a Normal bot center that has seen the local rusher dip goes HIGH over the next dip and
## wins the opening read (WIN cue, bar starting the bot's way).

const Driver := preload("res://tests/flow/bot_line_read_driver.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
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
	check(driver.setup(game), "the bot center faces the human rusher in pass pro")
	var camera := Camera3D.new()
	game.add_child(camera)
	var position: Vector2 = driver.blocker.position
	var focus := Vector3(position.x, 1.4, -position.y - 0.5)
	camera.look_at_from_position(focus + Vector3(2.2, 1.3, -5.8), focus)
	camera.make_current()
	_hold(KEY_C, true)
	_hold(KEY_W, true)
	for tick in 60:
		game._physics_process(Tick.DT)
		if not driver.reads.is_empty():
			break
	_hold(KEY_W, false)
	_hold(KEY_C, false)
	check(driver.reads == [LinePlay.Outcome.WIN], "the bot goes HIGH over the dip: %s" % [driver.reads])
	check(driver.rusher.engaged_with == driver.blocker.id and is_equal_approx(driver.rusher.leverage, T.READ_WIN_LEVERAGE),
		"the won read grabs him with the bar the bot's way")
	check("WIN" in game.line_hud.live_cues(), "the WIN cue pops over the pair")
	for frame in 12:
		await process_frame
	await capture("bot-read-win")
	finish()

func _hold(code: int, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()
