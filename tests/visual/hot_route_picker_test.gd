extends "res://tests/visual/harness.gd"
## #731: the hot-route prompt and the open play picker stay readable together.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.opening_kickoff = false
	game.auto_next = false
	root.add_child(game)
	current_scene = game
	game.configure(3)
	game.series.huddles = false
	game.series.start(0, 30.0)
	game.world.call_play("Mesh")
	game.set_controlled(game.my_id)
	game.set_physics_process(false)
	await _settle(game)
	_check_clear(game, "the default prompt and play picker are visible and clear")
	_key(game, KEY_H)
	await _settle(game)
	check(game.hot_route.label.text.begins_with("L WR:"), "H shows the selected receiver's instructions")
	_check_clear(game, "the selected receiver's instructions and play picker are fully visible")
	await capture("hot-route-picker-selection")

	var picker: Control = game.pres.overlay.picker
	picker.custom_minimum_size.x = 1050.0
	await _settle(game)
	_check_clear(game, "a wider picker leaves the same prompt readable below")
	var pill: Control = game.hot_route.pill
	check(pill.get_global_rect().position.y > picker.get_global_rect().end.y, "the wider picker uses the below-picker position")
	await capture("hot-route-picker-wide-menu")
	finish()

func _settle(game) -> void:
	for frame in 6:
		await process_frame
		game._render()

func _key(game, code: int) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = code
	game._unhandled_key_input(event)

func _check_clear(game, description: String) -> void:
	var pill: Control = game.hot_route.pill
	var picker: Control = game.pres.overlay.picker
	var bounds := pill.get_global_rect()
	check(picker.visible and pill.visible and root.get_visible_rect().encloses(bounds)
		and not bounds.intersects(picker.get_global_rect()), description)
