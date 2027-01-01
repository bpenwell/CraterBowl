extends "res://tests/visual/harness.gd"
## #309: once the player presses something on the pad, key hints name the pad button. A pad A
## press through the real Launch autoload turns a set defender's "SPACE ×2 TO ROAM" into
## "A ×2 TO ROAM"; a key press turns it back. Then, as the punt returner, a right-stick push
## (pad, no action) turns "PRESS SPACE FOR A FAIR CATCH" into "PRESS A FOR A FAIR CATCH".
## #662: still on the pad, your kickoff reads "PRESS RT TO KICK" (no "or click").

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	game.ai.defense_enabled = false
	var launch = root.get_node("Launch")
	var series = game.series
	var w = game.world
	var ov = game.pres.overlay
	var mine: int = w.get_athlete(game.my_id).team
	# Roam hint (#183): a set defender once the defense has called its play.
	series.start(1 - mine, 25.0)
	game.set_controlled(game.my_id)
	game.do_action({"a": "defense", "p": "cover_2"})
	await _frames(4)
	check(ov.status_l.text == "PRE-SNAP: SET  ·  SPACE ×2 TO ROAM", "keyboard first: %s" % ov.status_l.text)
	_button(JOY_BUTTON_A, true)
	_button(JOY_BUTTON_A, false)
	await _hud_tick()
	check(launch.pad_last, "an A press through Launch marks the pad")
	check(ov.status_l.text == "PRE-SNAP: SET  ·  A ×2 TO ROAM", "roam hint names A: %s" % ov.status_l.text)
	await _capture_still(game, game.my_id, "pad-hint-roam")
	var shift := InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.pressed = true
	root.push_input(shift)
	shift.pressed = false
	root.push_input(shift)
	check(not launch.pad_last, "a key press through Launch marks the keyboard")
	await _hud_tick()
	check(ov.status_l.text == "PRE-SNAP: SET  ·  SPACE ×2 TO ROAM", "a key press: back to SPACE (%s)" % ov.status_l.text)
	# Fair catch (#189): the bot offense punts; you return it.
	series.start(1 - mine, 30.0)
	series.downs.down = 4
	check(series.call_kick("punt"), "bot offense punts on 4th down")
	var ret = w.returner()
	game.set_controlled(ret.id)
	await _frames(5)
	check(w.snap(), "snap")
	for i in 90:
		await physics_frame
		if w.kicked:
			break
	check(w.kicked and w.ball.state == 1, "punt in the air")
	ret.position = game.ai._landing_point(w)
	await _frames(39)
	check(ov.status_l.text == "PRESS SPACE FOR A FAIR CATCH", "keyboard prompt: %s" % ov.status_l.text)
	_stick(0.9)   # the right stick only aims (stick_aim.gd; let go before a frame runs): it marks the pad and does nothing here
	_stick(0.0)
	await _hud_tick()
	check(ov.status_l.text == "PRESS A FOR A FAIR CATCH", "fair catch names A: %s" % ov.status_l.text)
	await _capture_still(game, ret.id, "pad-hint-fair-catch")
	# #662: your kickoff on a pad says RT alone; the pad has no click.
	series.start_match(1 - mine, false)
	series.tick(series.TOSS_REVEAL)   # #950: land the coin first; picks wait for it
	series.choose_toss(series.toss_winner, "receive")
	game.set_controlled(game.my_id)
	await _hud_tick()
	check(series.state == series.State.KICKOFF and w.offense_team == mine, "your kickoff")
	check(ov.status_l.text == "PRESS RT TO KICK", "pad kick prompt drops 'or click': %s" % ov.status_l.text)
	await _capture_still(game, game.my_id, "pad-hint-kickoff")
	finish()

## Freeze the match and frame the athlete, so the capture doesn't depend on camera easing.
func _capture_still(game, id: int, name: String) -> void:
	game.set_physics_process(false)
	game.set_process(false)
	var at: Vector3 = game.views[id].target_position()
	game.camera.look_at_from_position(at + Vector3(0, 8, 11), at + Vector3(0, 1, 0), Vector3.UP)
	await capture(name)
	game.set_physics_process(true)
	game.set_process(true)

func _button(button: JoyButton, down: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = down
	root.push_input(e)

func _stick(value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = JOY_AXIS_RIGHT_X
	e.axis_value = value
	root.push_input(e)

## The HUD text refreshes at overlay.TEXT_HZ (20 Hz). At 60 fps that is every 4th frame (3 x 1/60
## falls just short of 0.05), and capture() resumes after a frame's _process, so wait 6 frames.
func _hud_tick() -> void:
	await _frames(6)

func _frames(n: int) -> void:
	for i in n:
		await physics_frame
