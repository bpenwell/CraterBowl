extends "res://tests/visual/harness.gd"
## #519: the leverage bar. A center grabs a standing rusher (a tie), then mirrors each of his
## jukes: four mirrors fill the bar fast and the pancake floors the rusher for the longest down.
## #583: since #522 (src/game/line_pose.gd) a pancaked rusher is slammed onto his back (Hit_Knockback,
## as tests/visual/line_play_clips_test.gd asserts), not laid prone (Slide) as before.

const Tick := preload("res://src/sim/tick.gd")
const LinePlay := preload("res://src/sim/line_play.gd")
const LinePose := preload("res://src/game/line_pose.gd")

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
	var pancakes := []
	world.event.connect(func(n, d):
		if n == "pancake":
			pancakes.append(d))
	var grab := func(dir: Vector2) -> Dictionary: return {"dir": dir, "block": true, game.World.HUMAN: true}
	world.step({blocker.id: grab.call(Vector2.ZERO)}, Tick.DT)
	check(defender.engaged_with == blocker.id and defender.last_read == LinePlay.Outcome.TIE, "a tie: grabbed")
	for t in 60:
		var s := 1.0 if floori(t / 6.0) % 2 == 0 else -1.0
		world.step({blocker.id: grab.call(Vector2(s, 0)), defender.id: {"dir": Vector2(s, -0.3)}}, Tick.DT)
		if not pancakes.is_empty():
			break
	check(pancakes.size() == 1 and defender.engaged_with == -1, "mirrored jukes fill the bar: pancake")
	check(defender.is_grounded() and defender.recover_t > 2.0, "a fast fill floors him the longest (%.2f s)" % defender.recover_t)
	for i in 10:
		world.step({}, Tick.DT)
	game._render()
	var camera := Camera3D.new()
	game.add_child(camera)
	var focus := Vector3(x, 0.6, -40.0)
	camera.look_at_from_position(focus + Vector3(4.6, 1.4, 2.6), focus)
	camera.make_current()
	for i in 24:
		await process_frame
	var view = game.views[defender.id]
	check(view.line_pose.kind == LinePose.Kind.PANCAKED and view._cur == "u2/Hit_Knockback",
		"rusher view is slammed flat on the turf: pancaked (%s, %s)" % [LinePose.NAMES[view.line_pose.kind], view._cur])
	await capture("leverage-pancake")
	finish()
