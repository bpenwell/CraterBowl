extends "res://tests/visual/harness.gd"
## #534: show the higher-level clocks and clean-pocket results from live Grab reps.
## #970: the pocket-clock captures' coaching card names Grab on keyboard (HOLD RIGHT MOUSE).

const Driver := preload("res://tests/flow/blocking_station_driver.gd")
const Tick := preload("res://src/sim/tick.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await _capture_rep(2)
	await _capture_rep(3)
	finish()

func _capture_rep(level: int) -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	Driver.start(game, level)
	game.pov_enabled = false
	game.set_physics_process(false)
	game._render()
	for i in 24:
		await process_frame
	check(game.pres.overlay.coaching_text.text.contains("KEEP THE QB CLEAN FOR 2.5s"),
		"the level-%d coaching card shows the shorter pocket clock" % level)
	check(game.pres.overlay.coaching_text.text.contains("HOLD RIGHT MOUSE, READ HIS MOVE"),
		"the level-%d coaching card names Grab's key, filled from {grab} (#970)" % level)
	await capture("blocking-level-%d-pocket-clock" % level)

	var snap := InputEventKey.new()
	snap.keycode = KEY_SPACE
	snap.pressed = true
	Driver.hold_grab(true)
	game._unhandled_key_input(snap)
	check(game.world.phase == game.World.Phase.LIVE, "Space snaps the level-%d blocking rep" % level)
	for i in 182:
		game.input_override = Driver.grab(game.world, game.drill, true)["dir"]
		game._physics_process(Tick.DT)
	Driver.hold_grab(false)
	game.input_override = null
	check(game.drill.coach.rep_mirrors > 0, "the level-%d blocker matched a juke" % level)
	var expected_successes: int = (level - 1) * game.drill.LEVEL_EVERY + 1
	check(game.drill.successes == expected_successes and game.drill.last_result == "CLEAN POCKET",
		"mirroring earns a clean level-%d pocket (%s)" % [level, game.drill.last_result])
	for i in 24:
		await process_frame
	await capture("blocking-level-%d-rep-result" % level)
	current_scene = null
	game.queue_free()
	await process_frame
