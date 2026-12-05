extends "res://tests/visual/harness.gd"
## #482: a bot QB answers a blitz look. You play the LB and walk up into the box before the snap;
## the bot QB hot-routes the WR on your side from IN to SLANT. Captured from that WR's view: the
## pill names the QB's hot route and the team route art draws it red and wider.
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
	game.set_physics_process(false)
	game.series.huddles = false   # both teams already on the line: the read waits for huddles to break
	game.series.start(1, 30.0)    # the bots have the ball; you defend
	game.set_controlled(game.my_id)
	await process_frame
	game.set_process(false)
	var w = game.world
	var me = w.get_athlete(game.my_id)
	check(me.team != w.offense_team and me.role == me.Role.LB, "you are the defense's LB")
	me.position = Vector2(w.field.width * 0.5 + 2.0, w.los_y + 1.5)   # walked up, right of the ball
	game.ai.presnap_tick(w, [game.my_id], Tick.DT, 1, 10.0)
	var right = w.receivers_in_order()[1]
	check(w.play_name == "Mesh" and w.hot_route_id == right.id and w.route_of[right.id] == "SLANT",
		"the bot QB calls Mesh and hot-routes the right WR from IN to SLANT")
	check(w.phase == w.Phase.PRESNAP, "still pre-snap")
	game.my_id = right.id
	game.set_controlled(right.id)
	_settle(game)
	await process_frame
	check(game.hot_route.pill.visible and game.hot_route.label.text == "QB HOT ROUTE: SLANT",
		"the receiver's pill shows the bot QB's call: %s" % game.hot_route.label.text)
	check(game.route_mesh.get_surface_count() > 0, "route art is drawn")
	await capture("bot-hot-route-receiver")
	finish()

func _settle(game) -> void:
	game._render()
	for view in game.views:
		view.interpolate(1.0)
	game.camera.position = Vector3(20.0, 17.0, -12.0)
	game.camera.look_at(Vector3(20.0, 0.0, -37.0))
	game.pres.overlay.refresh(game, 0.1)
