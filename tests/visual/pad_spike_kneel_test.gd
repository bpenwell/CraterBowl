extends "res://tests/visual/harness.gd"
## #697: with the pad as the last device, the QB's late-half prompt names the LB chords
## ("LB+D-LEFT SPIKE  ·  LB+D-RIGHT KNEEL"; capture `pad-hint-spike-kneel`), and LB + D-Left
## through the real Launch pad layer spikes. Physics is off and the camera is settled by hand, as
## in spike_kneel_test.gd, so the capture is frame-exact.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.toss_seed = 0
	root.add_child(game)
	current_scene = game   # Launch translates pad input in the match scene
	game.set_physics_process(false)
	await process_frame
	game.auto_next = false
	game.pov_enabled = false
	game.play_picker_open = false
	var series = game.series
	series.huddles = false   # lined up at the snap, so the capture shows the formation
	series.start(0, 40.0)
	series.clock.quarter = 2
	series.clock.remaining = 40.0
	game.set_controlled(game.my_id)
	var launch = root.get_node("Launch")
	_button(JOY_BUTTON_LEFT_SHOULDER, true)   # a pad press: hints name pad inputs (#309)
	_button(JOY_BUTTON_LEFT_SHOULDER, false)
	check(launch.pad_last, "the pad is the last device")
	var overlay = game.pres.overlay
	overlay.banner_t = 0.0
	overlay.refresh(game, 1.0)
	check(overlay.status_l.text == "LB+D-LEFT SPIKE  ·  LB+D-RIGHT KNEEL", "the prompt names the pad chords (%s)" % overlay.status_l.text)
	game._render()
	game._update_camera(4.0)
	await capture("pad-hint-spike-kneel")

	_button(JOY_BUTTON_LEFT_SHOULDER, true)
	_button(JOY_BUTTON_DPAD_LEFT, true)
	_button(JOY_BUTTON_DPAD_LEFT, false)
	_button(JOY_BUTTON_LEFT_SHOULDER, false)
	for i in 3:
		await process_frame   # Launch's synthesized L reaches main.gd on the next flush
	check(game.world.phase == game.World.Phase.DEAD and series.last_result.get("type", "") == "incomplete",
		"LB + D-Left spikes: an incompletion at once")
	launch.pad_last = false
	finish()

func _button(button: JoyButton, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = down
	root.push_input(e)
