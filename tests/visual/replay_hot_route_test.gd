extends "res://tests/visual/harness.gd"
## #729: the next down's red hot-route pill disappears during an instant replay.

const Tick := preload("res://src/sim/tick.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.set_physics_process(false)
	game.configure(5)
	game.auto_next = false
	game.auto_replay = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	game.series.start(0, 35.0)
	game.set_controlled(game.my_id)
	_key(game, KEY_SPACE)
	await _frames(game, 30)
	game.world.carrier().position.x = -0.5
	await _frames(game, 3)
	_key(game, KEY_ENTER)
	await _frames(game, 4)
	check(game.hot_route.pill.visible, "the next down shows the QB's prompt")
	_key(game, KEY_V)
	_key(game, KEY_SPACE)
	await _frames(game, 6)
	check(game.replay_active and game.replay.paused, "V and Space pause the prior play")
	check(not game.hot_route.pill.visible, "the paused replay hides the live hot-route prompt")
	await capture("replay-without-live-hot-route")
	_key(game, KEY_V)
	await _frames(game, 6)
	check(not game.replay_active and game.hot_route.pill.visible, "V restores the live hot-route prompt")
	await capture("live-hot-route-restored")
	finish()

func _frames(game, count: int) -> void:
	for frame in count:
		game._physics_process(Tick.DT)
		await process_frame

func _key(game, code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
