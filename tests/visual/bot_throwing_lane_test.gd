extends "res://tests/visual/harness.gd"
## #615: run the same 3v3 Deep Shot from a real snap to the first possession.
const Tick := preload("res://src/sim/tick.gd")

const DT := Tick.DT

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	root.add_child(game)
	current_scene = game
	game.configure(3)
	game.set_physics_process(false)
	game.series.huddles = false
	game.series.start(0, 15.6)
	game.series.downs.down = 3
	game.set_controlled(game.my_id)
	var w = game.world
	w.call_play("Deep Shot")
	var received := []
	var read := func(name, data):
		if name in ["catch", "interception"]:
			received.append(w.get_athlete(data.by))
	w.event.connect(read)
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	game._unhandled_key_input(key)
	check(w.phase == w.Phase.LIVE, "Space starts 3v3 Deep Shot")
	for i in 360:
		w.step(game.ai.think(w, []), DT)
		if not received.is_empty() or w.phase == w.Phase.DEAD:
			break
	w.event.disconnect(read)
	check(not received.is_empty(), "someone fields the pass")
	if received.is_empty():
		finish()
		return
	var a = received[0]
	check(a.team == w.offense_team and a.position.x > w.field.width * 0.65,
		"the outside receiver takes possession (team %d at %.2f)" % [a.team, a.position.x])
	game._render()
	game._render()
	for i in 18:
		await process_frame
	var cam := Camera3D.new()
	cam.fov = 45.0
	root.add_child(cam)
	var view = game.views[a.id]
	var at := Vector3(a.position.x, 0.0, -a.position.y)
	var from: Vector3 = at + view.global_basis.x.normalized() * 3.6 - view.global_basis.z.normalized() * 2.8 + Vector3.UP * 1.7
	cam.look_at_from_position(from, at + Vector3.UP)
	cam.make_current()
	await capture("3v3-deep-shot-first-possession")
	finish()
