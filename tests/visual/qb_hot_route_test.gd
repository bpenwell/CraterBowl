extends "res://tests/visual/harness.gd"
## #347: the QB presses H then F to hot-route the left WR (Mesh: IN to CURL). Captures the
## QB's view (pill naming the hot route, the route drawn red and wider) and the hot-routed
## receiver's view of the same call.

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
	game.set_physics_process(false)
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)
	await process_frame
	game.set_process(false)
	var w = game.world
	game.do_action({"a": "play", "p": "Mesh"})
	game.play_picker_open = false
	var left = w.receivers_in_order()[0]
	_key(game, KEY_H)
	_key(game, KEY_F)
	_settle(game)
	await process_frame
	check(w.hot_route_id == left.id and w.route_of[left.id] == "CURL", "H then F hot-routes the left WR from IN to CURL")
	check(game.hot_route.pill.visible and game.hot_route.label.text.begins_with("HOT L WR: CURL"), "the QB's pill names the hot route")
	check(game.route_mesh.get_surface_count() > 0, "route art is drawn")
	await capture("hot-route-qb")
	game.my_id = left.id
	game.set_controlled(left.id)
	_settle(game)
	await process_frame
	check(game.hot_route.pill.visible and game.hot_route.label.text == "QB HOT ROUTE: CURL", "the receiver's pill shows the QB's call")
	await capture("hot-route-receiver")
	finish()

func _key(game, code: int) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.pressed = true
	game._unhandled_key_input(ev)

func _settle(game) -> void:
	game._render()
	for view in game.views:
		view.interpolate(1.0)
	game.camera.position = Vector3(20.0, 17.0, -12.0)
	game.camera.look_at(Vector3(20.0, 0.0, -37.0))
	game.pres.overlay.refresh(game, 0.1)
