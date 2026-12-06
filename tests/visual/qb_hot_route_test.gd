extends "res://tests/visual/harness.gd"
## #347: the QB presses H then F to hot-route the left WR (Mesh: IN to CURL). Captures the
## QB's view (pill naming the hot route, the route drawn red and wider) and the hot-routed
## receiver's view of the same call, then (#662) the QB's pill after a pad Y picks the next receiver,
## then (#743) the next down's pill with nobody picked.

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
	var qb_id: int = game.my_id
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
	# #662: back as the QB, a pad Y through the real Launch pad layer picks the next receiver
	# (the pad has no pitch button; Y stands in for H before the snap) and the pill names Y and B.
	game.my_id = qb_id
	game.set_controlled(qb_id)
	for down in [true, false]:
		var y := InputEventJoypadButton.new()
		y.button_index = JOY_BUTTON_Y
		y.pressed = down
		root.push_input(y)
	await process_frame
	await process_frame
	_settle(game)
	await process_frame
	var right = w.receivers_in_order()[1]
	check(root.get_node("Launch").pad_last and game.hot_route.target_id == right.id, "pad Y moves the pick to the right WR")
	check(game.hot_route.label.text == "R WR: %s   ·   B route  ·  Y next" % w.route_of[right.id], "the QB's pill names the pad buttons: %s" % game.hot_route.label.text)
	await capture("hot-route-qb-pad")
	# #743: the pick lasts one pre-snap. Snap, end the play and set up the next down: the QB's
	# pill asks for a new pick instead of reopening on last down's right WR.
	root.get_node("Launch").pad_last = false
	_key(game, KEY_SPACE)
	check(w.phase == w.Phase.LIVE, "Space snaps the play")
	_settle(game)
	game.series.last_result = {"type": "incomplete"}
	w.phase = w.Phase.DEAD
	_key(game, KEY_ENTER)
	game.play_picker_open = false
	_settle(game)
	await process_frame
	check(w.phase == w.Phase.PRESNAP and game.hot_route.target_id == -1, "the next down opens with nobody picked")
	check(game.hot_route.pill.visible and game.hot_route.label.text == "HOT ROUTE: H picks a receiver",
		"the QB's pill asks for a pick: %s" % game.hot_route.label.text)
	await capture("hot-route-next-down")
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
