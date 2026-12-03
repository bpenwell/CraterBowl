extends "res://tests/visual/harness.gd"
## #215: in-match hints name the player's bound key. Taunt rebound to Z (Settings -> Controls):
## the open taunt wheel's hub says "RELEASE Z", not the default X. Launch turns a Z press into
## the default X the match reads, so the wheel is opened with X here, as in taunt_wheel_test.gd.

const Controls := preload("res://src/ui/controls.gd")

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node_or_null("Launch")
	check(launch != null, "Launch autoload is up")
	var saved: Dictionary = launch.settings.bindings if launch else {}
	if launch:
		launch.settings.bindings = Controls.rebind({}, "taunt", KEY_Z)
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)
	game.set("mouse_captured_override", true)
	for frame in 60:   # let the camera settle on the huddle
		await process_frame
	var x := InputEventKey.new()
	x.keycode = KEY_X
	x.pressed = true
	game._unhandled_key_input(x)
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(60, -60)
	game._unhandled_input(drag)
	var w = game.taunt_wheel
	check(w.open and w.highlighted() == "nope", "wheel open, Nope highlighted")
	check(w.hub_lines(w.highlighted())[1] == "RELEASE Z", "hub names the rebound key: %s" % w.hub_lines(w.highlighted())[1])
	for frame in 10:   # past the fade-in
		await process_frame
	check(w.modulate.a == 1.0, "fade-in settled before the capture")
	await capture("taunt-wheel-rebound-z")
	if launch:
		launch.settings.bindings = saved
	finish()
