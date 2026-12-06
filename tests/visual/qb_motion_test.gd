extends "res://tests/visual/harness.gd"
## #348: the QB's pre-snap motion. You're the 5v5 QB on Slants; Z (the real key handler) sends
## the left WR in motion. After a fixed 50 sim ticks he has stepped back and is jogging across
## the formation, everyone else set; his route art starts from where he is and the pill says
## IN MOTION · SPACE SNAP. Captured from behind the offense.

const TICKS := 50

const Tick := preload("res://src/sim/tick.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(5)
	game.auto_next = false
	game.pov_enabled = false
	game.ai.defense_enabled = false
	game.set_physics_process(false)
	game.series.huddles = false   # on the line already: motion waits for a broken huddle
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)
	await process_frame
	game.set_process(false)
	var w = game.world
	check(w.get_athlete(game.my_id).role == game.Athlete.Role.QB, "you are the offense's QB")
	game.do_action({"a": "play", "p": "Slants"})
	game.play_picker_open = false
	var wr = w.receivers_in_order()[0]
	var start: Vector2 = wr.position
	_settle(game)
	check(game.pres.overlay.status_l.text == "Z MOTION", "the set QB's pill names the key: %s" % game.pres.overlay.status_l.text)
	var art_key: int = game.route_art._route_key
	var z := InputEventKey.new()
	z.keycode = KEY_Z
	z.pressed = true
	game._unhandled_key_input(z)
	check(w.motion_t >= 0.0 and w.motion_id == wr.id, "Z sends the left WR in motion")
	for i in TICKS:
		w.step({}, Tick.DT)
	check(w.phase == w.Phase.PRESNAP, "still pre-snap")
	check(wr.position.x > start.x + 2.0 and wr.position.y < start.y - 1.0, "he stepped back and jogs across: %s -> %s" % [start, wr.position])
	_settle(game)
	await process_frame
	check(game.pres.overlay.status_l.text == "IN MOTION  ·  SPACE SNAP", "the pill tells the QB to snap: %s" % game.pres.overlay.status_l.text)
	check(game.route_mesh.get_surface_count() > 0 and game.route_art._route_key != art_key, "the route art follows him")
	await capture("qb-motion")
	finish()

func _settle(game) -> void:
	game._render()
	for view in game.views:
		view.interpolate(1.0)
		view.set_process(false)
		view.anim.pause()
	game.camera.position = Vector3(20.0, 17.0, -12.0)
	game.camera.look_at(Vector3(20.0, 0.0, -37.0))
	game.pres.overlay.refresh(game, 0.1)
