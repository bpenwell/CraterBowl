extends "res://tests/visual/harness.gd"
## #983: the hot-route prompt clears the play-call menu at 1280x720 even when no sim tick runs after
## the menu lays out or reopens. Physics stays off and nothing calls `_render()` while the menu
## changes, so only display frames run (what net_quality_test's capture did when it caught the prompt
## under the menu). Default prompt first, then H's receiver prompt with the menu closed (back to top
## center) and reopened by Q (clear again, same text). Captures `hot-route-prompt-default` and
## `hot-route-prompt-selected`.

var game: Node3D

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	game.opening_kickoff = false
	game.auto_next = false
	root.add_child(game)
	current_scene = game
	game.configure(3)
	game.pov_enabled = false
	game.series.huddles = false
	game.series.start(0, 30.0)
	game.world.call_play("Mesh")
	game.set_controlled(game.my_id)
	game.set_physics_process(false)
	game._render()   # the one sim tick: the prompt shows before the menu has laid out
	var center: float = game.world.field.width * 0.5
	var camera := Camera3D.new()   # fixed, so no camera easing moves the pixels
	root.add_child(camera)
	camera.global_position = Vector3(center, 7.0, -18.0)
	camera.look_at(Vector3(center, 0.0, -50.0))
	camera.make_current()
	await _frames()
	check(root.get_visible_rect().size == Vector2(1280, 720), "the case renders at 1280x720")
	check(game.hot_route.label.text.begins_with("HOT ROUTE:"), "the default prompt: '%s'" % game.hot_route.label.text)
	_check_clear("the default prompt clears the play-call menu")
	await capture("hot-route-prompt-default")

	_key(KEY_Q)
	await _frames()
	_key(KEY_H)
	game._render()   # the sim tick that writes H's text, with the menu closed
	await _frames()
	var pill: Rect2 = game.hot_route.pill.get_global_rect()
	check(not game.pres.overlay.picker.visible and game.hot_route.label.text.begins_with("L WR:"),
		"Q closes the menu, H picks the left receiver: '%s'" % game.hot_route.label.text)
	check(absf(pill.get_center().x - 640.0) <= 1.0 and pill.position.y < 40.0, "with the menu closed the prompt sits top center %s" % [pill])
	_key(KEY_Q)
	await _frames()
	_check_clear("Q reopens the menu and the same receiver prompt moves clear of it")
	await capture("hot-route-prompt-selected")
	finish()

## Display frames only (no sim tick), enough for the menu's deferred container layout to land.
func _frames() -> void:
	for frame in 8:
		await process_frame

func _key(code: int) -> void:
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = code
	game._unhandled_key_input(event)

func _check_clear(description: String) -> void:
	var pill: Rect2 = game.hot_route.pill.get_global_rect()
	var picker: Rect2 = game.ctx.play_picker_rect()
	check(game.hot_route.pill.visible and picker.has_area() and root.get_visible_rect().encloses(pill)
		and not pill.intersects(picker), "%s (prompt %s, menu %s)" % [description, pill, picker])
