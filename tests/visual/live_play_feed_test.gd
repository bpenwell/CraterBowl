extends "res://tests/visual/harness.gd"
## #873: show the passers' names and recorded gain after a real snap, pass, and sideline ruling.

const Tick := preload("res://src/sim/tick.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.opening_kickoff = false
	game.configure(3)
	game.auto_next = false
	game.pov_enabled = false
	game.set_physics_process(false)
	game.series.huddles = false
	game.series.start(0, 25.0)
	game.set_controlled(game.my_id)
	game.player_name = "Coach"
	game.play_picker_open = false
	await process_frame

	_key(game, KEY_SPACE)
	var world = game.world
	var qb = world.carrier()
	var receiver = world.find_role(0, game.Athlete.Role.WR)
	check(qb != null and receiver != null, "the play opens with a quarterback and receiver")
	if qb == null or receiver == null:
		await finish()
		return
	game.lobby.add(7, "Ben")
	game.roster.claim(7, game.roster.slot_of_athlete(receiver.id))
	for athlete in world.athletes:
		athlete.position = Vector2(25.0, 40.0 + athlete.id * 2.0)
	qb.position = Vector2(12.0, 22.0)
	receiver.position = Vector2(12.0, 37.0)
	game.aim_point = receiver.position
	_key(game, KEY_J)
	for _i in Tick.HZ:
		if world.ball.is_held_by(receiver.id):
			break
		world.step({}, Tick.DT)
	check(world.ball.is_held_by(receiver.id), "J completes the pass to Ben")
	receiver.position = Vector2(-0.2, 37.0)
	world.step({}, Tick.DT)
	check(world.phase == game.World.Phase.DEAD, "running out of bounds ends the play")
	game._render()
	for view in game.views:
		view.interpolate(1.0)
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position = Vector3(20.0, 12.0, -10.0)
	camera.look_at(Vector3(20.0, 1.0, -34.0))
	camera.make_current()
	await process_frame
	await process_frame

	var result := game.find_child("LastPlayResult", true, false) as Label
	check(result != null and result.visible and result.text == "Coach to Ben for 12 yd, out of bounds",
		"the HUD shows both players, the gain and the out-of-bounds ruling")
	await capture("named-pass-result")
	await finish()

func _key(game, code: int) -> void:
	var input := InputEventKey.new()
	input.keycode = code
	input.pressed = true
	game._unhandled_key_input(input)
