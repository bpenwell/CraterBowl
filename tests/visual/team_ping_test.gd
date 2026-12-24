extends "res://tests/visual/harness.gd"
## #862: two team pings on the field, as a teammate sees them: the local player's B on open turf
## (a ring on the spot) and a bot teammate's ping on an athlete (the marker stands on him).
## The sim is paused and the camera settles before the capture.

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
	await _frames(45)
	var event := InputEventKey.new()
	event.keycode = KEY_B
	event.pressed = true
	game._unhandled_key_input(event)
	var mine: Dictionary = game.team_ping.pings.get(game.my_id, {})
	check(mine.get("target", -2) == -1, "B on open turf at the screen centre marks the spot (%s)" % [mine])
	var me = game.world.get_athlete(game.my_id)
	var mate = _visible_teammate(game, me)
	check(mate != null, "a teammate is on screen to mark")
	var bot := -1
	for a in game.world.athletes:
		if a.team == me.team and a.id != me.id and a != mate:
			bot = a.id
			break
	check(game.team_ping.relay(bot, mate.id, Vector2.ZERO), "a bot teammate marks the receiver")
	await _frames(12)
	var marker: Node3D = game.team_ping.find_child("Ping%d" % bot, false, false)
	var at: Vector3 = game.views[mate.id].global_position
	check(marker.visible and Vector2(marker.position.x, marker.position.z).distance_to(Vector2(at.x, at.z)) < 0.01,
		"the athlete ping stands on him")
	check(game.team_ping.find_child("Ping%d" % game.my_id, false, false).visible, "the spot ping still shows")
	await capture("team-ping-spot-and-athlete")
	await finish()

## The local team's receiver drawn nearest the middle of the screen.
func _visible_teammate(game, me):
	var best = null
	var best_d := INF
	var size: Vector2 = game.get_viewport().get_visible_rect().size
	for a in game.world.athletes:
		var at: Vector3 = game.views[a.id].global_position
		if a.team != me.team or a.id == me.id or game.camera.is_position_behind(at):
			continue
		var d := absf(game.camera.unproject_position(at).x - size.x * 0.5)
		if a.role == game.Athlete.Role.WR and d < best_d:
			best = a
			best_d = d
	return best

func _frames(count: int) -> void:
	for i in count:
		await process_frame
