extends "res://tests/visual/harness.gd"
## #458: drawn bodies keep a body apart (components/body_spacing.gd). A rusher a backer drives
## into his blocker, and eight players driving in on a loose ball, sit up to ~0.35 yd inside
## each other in the sim; the drawn bodies stand a body apart. The world is stepped by hand (no
## AI, no physics process), the spread eases out over 24 frames and poses are frozen, so both
## captures are reproducible.

const Tick := preload("res://src/sim/tick.gd")
const Ball := preload("res://src/sim/ball.gd")
const GAP := 0.85   # yd between drawn body centres: BODY_RADIUS * 2 less a few cm for a crowd

var game

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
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
	var x: float = world.field.width * 0.5
	var camera := Camera3D.new()
	game.add_child(camera)
	camera.make_current()

	# A block: the backer drives the rusher into the center.
	var blocker = world.find_role(0, game.Athlete.Role.C)
	var rusher = world.find_role(1, game.Athlete.Role.DL)
	var backer = world.find_role(1, game.Athlete.Role.LB)
	blocker.position = Vector2(x, 39.6)
	blocker.facing = Vector2.DOWN
	rusher.position = Vector2(x, 40.5)
	rusher.facing = Vector2.UP
	backer.position = Vector2(x + 0.2, 41.4)
	backer.facing = Vector2.UP
	var rush := {"dir": Vector2.UP, "sprint": true}
	for i in 3:   # the third tick of the drive: the sim has the rusher deepest in the blocker
		world.step({rusher.id: rush, backer.id: rush}, Tick.DT)
	check(rusher.engaged_with == blocker.id, "the rusher is blocked")
	await _show()
	var trio := [blocker, rusher, backer]
	var drawn := _gap(trio)
	check(drawn >= GAP, "drawn rusher, blocker and backer stay a body apart (closest %.3f yd; sim %.3f)" % [drawn, _sim_gap(trio)])
	var focus := Vector3(blocker.position.x, 1.0, -(blocker.position.y + rusher.position.y) * 0.5)
	camera.look_at_from_position(focus + Vector3(4.6, 0.7, 0.8), focus)
	await _capture_pose("body-spacing-block")

	# A loose ball with eight players driving in on it from every side.
	var spot := Vector2(x, 52.0)
	world.ball.state = Ball.State.LOOSE
	world.ball.holder_id = -1
	world.ball.position = Vector3(spot.x, spot.y, 0.0)
	world.ball.velocity = Vector3.ZERO
	var pile: Array = []
	for a in world.athletes:
		a.engaged_with = -1
		if a.role != game.Athlete.Role.QB and pile.size() < 8:
			pile.append(a)
	for k in pile.size():
		pile[k].position = spot + Vector2.from_angle(TAU * k / pile.size()) * 3.0
	for i in 45:
		var inputs := {}
		for a in pile:
			inputs[a.id] = {"dir": (spot - a.position).normalized(), "sprint": true}
		world.step(inputs, Tick.DT)
	await _show()
	drawn = _gap(pile)
	check(drawn >= GAP, "the drawn pile keeps its bodies apart (closest %.3f yd; sim %.3f)" % [drawn, _sim_gap(pile)])
	focus = Vector3(spot.x, 0.8, -spot.y)
	camera.look_at_from_position(focus + Vector3(4.0, 3.4, 3.0), focus)
	await _capture_pose("body-spacing-pile")
	finish()

## Show the sim as it stands (placed twice: no interpolation between ticks) and let the drawn
## spread ease out.
func _show() -> void:
	game._render()
	game._render()
	for i in 24:
		await process_frame

## Closest two drawn bodies among these athletes (yd, on the turf plane).
func _gap(athletes: Array) -> float:
	var out := INF
	for p in athletes.size():
		for q in range(p + 1, athletes.size()):
			var a: Vector3 = game.views[athletes[p].id].position
			var b: Vector3 = game.views[athletes[q].id].position
			out = minf(out, Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z)))
	return out

func _sim_gap(athletes: Array) -> float:
	var out := INF
	for p in athletes.size():
		for q in range(p + 1, athletes.size()):
			out = minf(out, athletes[p].position.distance_to(athletes[q].position))
	return out

## Poses frozen for a reproducible capture.
func _capture_pose(name: String) -> void:
	for view in game.views:
		if view.anim:
			view.anim.seek(0.25, true)
			view.anim.pause()
	await capture(name)
