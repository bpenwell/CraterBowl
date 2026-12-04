extends "res://tests/visual/harness.gd"
## #91: in the last minute of Q2 the QB's status line shows the spike / kneel keys
## (`spike-kneel-prompt`); L spikes and the dead-ball line reads SPIKE (`spike-dead-ball`).
## Physics is off and the camera is settled by hand, so both captures are frame-exact.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	game.toss_seed = 0
	root.add_child(game)
	current_scene = game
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
	var overlay = game.pres.overlay
	overlay.banner_t = 0.0
	overlay.refresh(game, 1.0)
	check(overlay.status_l.text == "L SPIKE  ·  N KNEEL", "late-half QB prompt (%s)" % overlay.status_l.text)
	game._render()
	game._update_camera(4.0)
	await capture("spike-kneel-prompt")

	_key(game, KEY_L)
	check(game.world.phase == game.World.Phase.DEAD and series.last_result.get("type", "") == "incomplete",
		"L spikes: an incompletion at once")
	overlay.banner_t = 0.0
	overlay.refresh(game, 1.0)
	check(overlay.status_l.text == "SPIKE", "dead-ball line says SPIKE (%s)" % overlay.status_l.text)
	check(overlay.clock_l.text == series.clock.label() and series.clock.remaining == 40.0, "no time off the clock")
	game._render()
	game._update_camera(4.0)
	await capture("spike-dead-ball")
	finish()

func _key(game, code: int) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	game._unhandled_key_input(event)
