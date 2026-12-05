extends "res://tests/visual/harness.gd"
## #674: a built-in blitz shows its pressure before the snap. You defend a 5v5 and call Edge Blitz
## (the real "defense" action); your LB walks up from 5 yd to the call's "show" depth (2 yd), right
## behind the DL, and the bot QB reads that look and hot-routes a WR to a SLANT (#482). Captured
## from behind the offense, the QB's side of the ball. Huddles off and no process: same frame each run.
const Tick := preload("res://src/sim/tick.gd")

const DT := Tick.DT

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
	game.series.huddles = false   # both teams already on the line
	game.series.start(1, 30.0)    # the bots have the ball; you defend
	game.set_controlled(game.my_id)
	await process_frame
	game.set_process(false)
	var w = game.world
	var me = w.get_athlete(game.my_id)
	check(me.team != w.offense_team and me.role == me.Role.LB, "you are the defense's LB")
	check(is_equal_approx(me.position.y - w.los_y, 5.0), "Cover 2: the LB lines up 5 yd off the ball")
	check(game.do_action({"a": "defense", "p": "edge_blitz"}) and w.defensive_call == "edge_blitz", "you call Edge Blitz")
	check(is_equal_approx(me.position.y - w.los_y, 2.0) and is_equal_approx(me.position.x, w.field.width * 0.5),
		"the LB walks up to 2 yd, over the ball: %s" % str(me.position - Vector2(0.0, w.los_y)))
	game.ai.presnap_tick(w, [game.my_id], DT, 1, 10.0)
	check(w.phase == w.Phase.PRESNAP and w.hot_route_id >= 0 and w.route_of.get(w.hot_route_id) == "SLANT",
		"the bot QB reads the blitz and hot-routes a WR to a SLANT")
	game._render()
	for view in game.views:
		view.interpolate(1.0)
	var cx: float = w.field.width * 0.5
	game.camera.position = Vector3(cx, 7.0, -(w.los_y - 9.0))
	game.camera.look_at(Vector3(cx, 0.0, -(w.los_y + 3.0)))
	game.pres.overlay.refresh(game, 0.1)
	await capture("blitz-look-edge")
	finish()
