extends "res://tests/visual/harness.gd"
## #861: show a quarterback's quick-chat choices and the resulting team line.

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
	await _frames(12)
	_key(game, true)
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(0.0, -80.0)
	game._unhandled_input(drag)
	await _frames(12)
	check(game.taunt_wheel.open and game.taunt_wheel.highlighted() == "call", "QB highlights the role callout")
	await capture("qb-team-chat-wheel")
	_key(game, false)
	var line := game.find_child("TeamCallout", true, false) as Label
	check(line != null and line.visible and line.text.ends_with("Hot route!"), "the approved call is visible")
	await capture("qb-team-chat-callout")
	await finish()

func _key(game, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_U
	event.pressed = pressed
	game._unhandled_key_input(event)

func _frames(count: int) -> void:
	for i in count:
		await process_frame
