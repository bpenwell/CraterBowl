extends "res://tests/visual/harness.gd"
## #963: 7v7's throw clock (THROW_CLOCK_RUSH; #956's 3v3 one is throw_clock_test.gd). The human QB
## holds the snap behind the line with nobody rushing (no bot input at all): the status pill counts
## THROW CLOCK down, and at 0 the play ends as a SACK where he stood.
## World steps with no input (deterministic), then the camera settles before each capture.

const Tick := preload("res://src/sim/tick.gd")
const T := preload("res://src/sim/tuning.gd")
const DT := 1.0 / Tick.HZ

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.toss_seed = 0
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(7)
	game.auto_next = false
	game.pov_enabled = false
	game.play_picker_open = false
	game.set_physics_process(false)
	game.series.start(0, 40.0)
	game.set_controlled(game.my_id)
	await process_frame
	_settle(game)   # the HUD has drawn the down before the snap (its dead-ball line measures from it)
	_key(game, KEY_SPACE)
	var world = game.world
	for i in 60:   # the snap flies back to the QB
		if world.carrier() != null:
			break
		world.step({}, DT)
	var qb = world.carrier()
	check(qb != null and qb.id == game.my_id and world.phase == game.World.Phase.LIVE, "Space snaps it to the 7v7 QB")
	for i in int((T.THROW_CLOCK_RUSH - 2.0) * Tick.HZ):
		world.step({}, DT)
	var overlay = game.pres.overlay
	_settle(game)
	check(overlay.status_l.text == "THROW CLOCK 2.0", "the status pill counts the throw clock (%s)" % overlay.status_l.text)
	await capture("throw-clock-7v7-count")
	for i in int(2.0 * Tick.HZ) + 2:
		if world.phase != game.World.Phase.LIVE:
			break
		world.step({}, DT)
	check(world.phase == game.World.Phase.DEAD and game.last_whistle == "TACKLE", "the clock blows the play dead")
	_settle(game)
	check(overlay.status_l.text == "SACK  ·  %+d" % roundi(qb.position.y - 40.0), "the dead-ball line says SACK (%s)" % overlay.status_l.text)
	await capture("throw-clock-7v7-sack")
	finish()

## Same pixels every run: views at the sim state, camera eased all the way, HUD refreshed.
func _settle(game) -> void:
	game._render()
	for view in game.views:
		view.interpolate(1.0)
	game._update_camera(4.0)
	game.pres.overlay.banner_t = 0.0
	game.pres.overlay.refresh(game, 1.0)

func _key(game, code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
