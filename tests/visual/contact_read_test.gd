extends "res://tests/visual/harness.gd"
## #518: the contact read decides the opening hit. A center holding Low meets a set rusher
## (MID): the chop drops the rusher on the turf with no engagement.

const Tick := preload("res://src/sim/tick.gd")
const LinePlay := preload("res://src/sim/line_play.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(5)
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 40.0)
	game.set_controlled(game.my_id)
	await physics_frame
	var snap := InputEventKey.new()
	snap.keycode = KEY_SPACE
	snap.pressed = true
	game._unhandled_key_input(snap)
	var world = game.world
	check(world.phase == world.Phase.LIVE, "Space snaps the ball")
	game.set_physics_process(false)
	for i in 35:
		world.step({}, Tick.DT)
	var blocker = world.find_role(0, game.Athlete.Role.C)
	var defender = world.find_role(1, game.Athlete.Role.DL)
	check(blocker != null and defender != null, "both linemen are on the field")
	if blocker == null or defender == null:
		finish()
		return
	var x: float = world.field.width * 0.5
	blocker.position = Vector2(x, 39.6)
	blocker.facing = Vector2.DOWN
	defender.position = Vector2(x, 40.5)
	defender.facing = Vector2.UP
	world.play_name = "Inside Zone"   # chops are run-call (DRIVE) only since #520
	check(world.block_mode() == LinePlay.Mode.DRIVE, "a run call blocks DRIVE")
	world.step({blocker.id: {"low": true}}, Tick.DT)
	check(defender.last_read == LinePlay.Outcome.CHOP and blocker.last_read == LinePlay.Outcome.CHOP, "the read is a chop")
	check(defender.engaged_with == -1 and defender.is_grounded(), "chopped rusher is down, not engaged")
	for i in 10:   # still down (get-up starts at 0.7 s left)
		world.step({}, Tick.DT)
	game._render()
	var camera := Camera3D.new()
	game.add_child(camera)
	var focus := Vector3(x, 0.6, -40.0)
	camera.look_at_from_position(focus + Vector3(4.6, 1.4, 2.6), focus)
	camera.make_current()
	for i in 24:
		await process_frame
	var clip: String = game.views[defender.id]._cur   # #522: the chopped rusher somersaults (Roll), then lies prone
	check(clip == "Roll" or clip == game.views[defender.id].PRONE_CLIP, "chopped rusher view rolls over / lies on the turf (%s)" % clip)
	await capture("contact-read-chop")
	finish()
