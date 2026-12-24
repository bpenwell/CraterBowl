extends "res://tests/visual/harness.gd"
## #862: team pings on the field, as the quarterback's team sees them. The QB lines up behind the
## follow camera and presses B (the ping marks what sits at the centre of the screen: a defender
## within 2 yd, else the turf), and a teammate marks a defender on the right. The camera settles
## before the capture.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	game.configure(7)
	game.ai.defense_enabled = false
	game.pov_enabled = false   # the follow camera: the field ahead, not the passer's shoulder view
	game.mouse_captured_override = false
	game.series.start(0, 30.0)
	game.series.clock.new_play()
	game.set_controlled(game.my_id)
	game.play_picker_open = false
	game.do_action({"a": "play", "p": "Mesh"})
	for i in 400:   # the huddle (src/sim/huddle.gd) breaks and the offense lines up
		if game.world.huddle == game.world.Huddle.NONE:
			break
		await process_frame
	await _settle(game)
	var event := InputEventKey.new()
	event.keycode = KEY_B
	event.pressed = true
	game._unhandled_key_input(event)
	var me = game.world.get_athlete(game.my_id)
	var mine: Dictionary = game.team_ping.pings.get(me.id, {})
	check(not mine.is_empty(), "B pings the centre of the screen (%s)" % [mine])
	var mate = null
	var marked = null
	for a in game.world.athletes:
		if mate == null and a.team == me.team and a.id != me.id:
			mate = a
		var right := Vector2(me.position.x + 6.0, game.world.los_y + 2.0)
		if a.team != me.team and a.id != mine.get("target", -1) and (marked == null
				or a.position.distance_to(right) < marked.position.distance_to(right)):
			marked = a
	check(game.team_ping.relay(mate.id, marked.id, Vector2.ZERO), "a teammate marks a defender")
	await _frames(6)
	check(game.world.phase == game.World.Phase.PRESNAP, "still before the snap")
	var on_him: Node3D = game.team_ping.find_child("Ping%d" % mate.id, false, false)
	var at: Vector3 = game.views[marked.id].global_position
	check(on_him.visible and Vector2(on_him.position.x, on_him.position.z).distance_to(Vector2(at.x, at.z)) < 0.01,
		"the athlete ping stands on the defender")
	check(game.team_ping.find_child("Ping%d" % me.id, false, false).visible, "the QB's ping shows too")
	await capture("team-ping-presnap")
	await finish()

## Wait until the follow camera stops moving (reproducible captures, #124).
func _settle(game) -> void:
	var last: Transform3D = game.camera.global_transform
	var still := 0
	for frame in 400:
		await process_frame
		var t: Transform3D = game.camera.global_transform
		still = 0 if t.origin.distance_to(last.origin) > 0.0001 or not t.basis.is_equal_approx(last.basis) else still + 1
		last = t
		if still >= 3:
			break

func _frames(count: int) -> void:
	for i in count:
		await process_frame
