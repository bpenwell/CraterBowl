extends "res://tests/visual/harness.gd"
## #207: on 4th down a pad player calls the kick with RB + D-Right (the kick call used to be a
## fixed K with no pad input), through the real Launch pad layer. The pill then names the chord:
## "PUNT  ·  PRESS RB+D-RIGHT TO CHANGE". Capture: pad-hint-kick-call.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	game.ai.defense_enabled = false
	var w = game.world
	var ov = game.pres.overlay
	var mine: int = w.get_athlete(game.my_id).team
	game.series.start(mine, 30.0)
	game.series.downs.down = 4
	game.set_controlled(game.my_id)
	await _frames(4)
	_button(JOY_BUTTON_RIGHT_SHOULDER, true)
	_button(JOY_BUTTON_DPAD_RIGHT, true)
	_button(JOY_BUTTON_DPAD_RIGHT, false)
	_button(JOY_BUTTON_RIGHT_SHOULDER, false)
	await _frames(6)   # the HUD text refreshes at 20 Hz
	check(w.kick_play == "punt", "RB + D-Right calls a punt (%s)" % w.kick_play)
	check(ov.status_l.text == "PUNT  ·  PRESS RB+D-RIGHT TO CHANGE", "the pill names the pad chord: %s" % ov.status_l.text)
	# Freeze the match and frame the punter, so the capture doesn't depend on camera easing.
	game.set_physics_process(false)
	game.set_process(false)
	var at: Vector3 = game.views[game.my_id].target_position()
	game.camera.look_at_from_position(at + Vector3(0, 8, 11), at + Vector3(0, 1, 0), Vector3.UP)
	await capture("pad-hint-kick-call")
	root.get_node("Launch").pad_last = false
	finish()

func _button(button: JoyButton, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = down
	root.push_input(e)

func _frames(n: int) -> void:
	for i in n:
		await physics_frame
