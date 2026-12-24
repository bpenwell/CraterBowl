extends "res://tests/visual/harness.gd"
## #862: two team pings on the field, as a teammate sees them: the local quarterback's B marks the
## defender at the centre of the screen (the marker stands on him), and a teammate marks open turf
## downfield (a ring on the spot). The sim is paused and the camera settles before the capture.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.opening_kickoff = false
	game.configure(7)
	game.series.start(0, 35.0)
	game.set_controlled(game.my_id)
	game.mouse_captured_override = false
	game.play_picker_open = false
	game.pov_enabled = false   # the follow camera: the field ahead, not the passer's shoulder view
	game._render()   # the paused sim: draw everyone where series.start() lined them up
	await _frames(45)
	var event := InputEventKey.new()
	event.keycode = KEY_B
	event.pressed = true
	game._unhandled_key_input(event)
	var me = game.world.get_athlete(game.my_id)
	var mine: Dictionary = game.team_ping.pings.get(me.id, {})
	var marked = game.world.get_athlete(mine.get("target", -1))
	check(marked != null and marked.team != me.team, "B marks the defender at the screen centre (%s)" % [mine])
	var mate = null
	for a in game.world.athletes:
		if a.team == me.team and a.id != me.id:
			mate = a
			break
	var spot := Vector2(me.position.x + 8.0, game.world.los_y + 18.0)
	check(game.team_ping.relay(mate.id, -1, spot), "a teammate marks open turf downfield")
	await _frames(12)
	var on_him: Node3D = game.team_ping.find_child("Ping%d" % me.id, false, false)
	var at: Vector3 = game.views[marked.id].global_position if marked != null else Vector3.INF
	check(on_him.visible and Vector2(on_him.position.x, on_him.position.z).distance_to(Vector2(at.x, at.z)) < 0.01,
		"the athlete ping stands on him")
	var on_spot: Node3D = game.team_ping.find_child("Ping%d" % mate.id, false, false)
	check(on_spot.visible and Vector2(on_spot.position.x, -on_spot.position.z).distance_to(spot) < 0.01, "the spot ping sits on the spot")
	await capture("team-ping-athlete-and-spot")
	await finish()

func _frames(count: int) -> void:
	for i in count:
		await process_frame
