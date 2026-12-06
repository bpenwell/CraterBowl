extends "res://tests/visual/harness.gd"
## #298: Start opens the pause menu and Controls shows the button and trigger reference.
## #207: it lists the RB + d-pad chords (timeout, taunt, scoreboard, kick call); #697: and the
## LB + d-pad clock plays (spike, kneel).

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	game.series.start(0, 30.0)
	game.set_controlled(game.my_id)
	game.set_physics_process(false)
	game.set_process(false)
	game._render()
	game.camera.look_at_from_position(Vector3(0, 14, 12), Vector3.ZERO, Vector3.UP)
	var launch = root.get_node("/root/Launch")
	var start := InputEventJoypadButton.new()
	start.button_index = JOY_BUTTON_START
	start.pressed = true
	root.push_input(start)
	check(launch.overlay_open(), "Start opens the pause menu")
	if not launch.overlay_open():
		finish()
		return
	for i in 3:
		await process_frame
	await capture("pause-menu")

	var button: Button = launch._overlay.find_child("ControlsButton", true, false)
	button.pressed.emit()
	var help = launch._overlay.find_child("ControlsHelp", true, false)
	check(help != null, "Controls opens from the pause menu")
	if help == null:
		finish()
		return
	help.buttons["gamepad"].pressed.emit()
	for i in 3:
		await process_frame
	check(help.current_tab() == "gamepad", "Gamepad tab is visible")
	var rows: Dictionary = help.rows("gamepad")
	var expected := {"Move": ["L-STICK"], "Aim": ["R-STICK"], "Low": ["LB"], "Grab": ["LT"], "Lob": ["RB"],
		"Sprint": ["L3"], "Replay": ["BACK"], "Next play": ["D-UP"], "Dash": ["D-DOWN"],
		"Extra point": ["D-LEFT"], "Two-point try": ["D-RIGHT"], "Menu": ["START"],
		"Timeout": ["RB+D-UP"], "Kick call": ["RB+D-RIGHT"], "Taunt": ["RB+D-DOWN"], "Scoreboard": ["RB+D-LEFT"],
		"Spike": ["LB+D-LEFT"], "Kneel": ["LB+D-RIGHT"]}
	for label in expected:
		check(rows.get(label) == expected[label], "Controls shows the inputs for " + label)
	check(root.get_visible_rect().encloses(help.pages["gamepad"].get_global_rect()), "gamepad help fits on screen")
	check(root.get_visible_rect().encloses(help.get_global_rect()), "controls fit on screen")
	await capture("pause-gamepad-help")
	finish()
