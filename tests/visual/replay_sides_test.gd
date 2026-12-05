extends "res://tests/visual/harness.gd"
## #625: the Q2 end zone and QB build follow the replayed drive, then return to the defense.

const Tick := preload("res://src/sim/tick.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.configure(7)
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 19.0)
	game.series.clock.quarter = 2
	game.series.downs.down = 4
	var qb = game.world.find_role(0, game.Athlete.Role.QB)
	game.set_controlled(qb.id)
	_key(game, KEY_SPACE)
	await _frames(game, 30)
	var view = game.views[qb.id]
	var offense: Vector3 = view.scale
	game.world.carrier().position.x = -0.5
	await _frames(game, 3)
	_key(game, KEY_ENTER)
	await _frames(game, 4)
	var defense: Vector3 = view.scale
	check(game.world.offense_team == 1 and offense != defense, "fourth down turns the QB into a defender")
	check(_paint_is(game, 0), "Q2's new offense defends the Helios end")
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.fov = 58.0
	_key(game, KEY_V)
	_key(game, KEY_SPACE)
	await _frames(game, 4)
	check(game.replay_active and game.replay.paused and game.world.offense_team == 1, "the replay pauses over the new drive")
	check(view.scale == offense and _paint_is(game, 1),
		"the recording restores the Q2 QB build and Nebula paint (%s)" % game.replay.plays[0].get("context", ""))
	_focus(camera, view)
	await capture("replay-turnover-recorded-side")
	_key(game, KEY_V)
	await _frames(game, 4)
	check(not game.replay_active and view.scale == defense and _paint_is(game, 0), "the live drive's build and paint return")
	_focus(camera, view)
	await capture("replay-turnover-back-live")
	finish()

func _frames(game, count: int) -> void:
	for frame in count:
		game._physics_process(Tick.DT)
		await process_frame

func _paint_is(game, team: int) -> bool:
	var turf: GeometryInstance3D = game.field_root.get_node("Turf")
	var material: ShaderMaterial = turf.material_override
	var color: Color = material.get_shader_parameter("home_color")
	var nameplate: Label3D = game.field_root.get_node("EndZoneName0")
	return color.is_equal_approx(game.TEAM_COLORS[team]) and nameplate.text == ["HELIOS", "NEBULA"][team]

func _focus(camera: Camera3D, view) -> void:
	var at: Vector3 = view.position
	camera.look_at_from_position(at + Vector3(4.5, 3.7, -6.0), at + Vector3(0, 0.8, 4))
	camera.make_current()

func _key(game, code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
