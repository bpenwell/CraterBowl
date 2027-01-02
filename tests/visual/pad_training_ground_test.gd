extends "res://tests/visual/harness.gd"
## #989: no pad button goes back to the training ground (Backspace does on keys), so on a pad the
## cards name the pause menu, whose TRAINING GROUND button does it. A right-stick push (marks the
## pad, does nothing) on the finished tutorial: `tutorial-complete-pad`, the last card naming THE
## PAUSE MENU (START), never Backspace. A real pad Start press through Launch opens the menu:
## `pause-menu-training-ground`, TRAINING GROUND between Controls and Leave match. Pressing it
## closes the menu, unpauses and loads the training ground: `training-ground-card-pad`, the hub
## card on a pad. Reproducible: the tutorial runs a fixed SETTLE frames with no input, the hub
## waits for the follow camera to stop, and each capture freezes the scene first.

const SETTLE := 60

var launch

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	launch = root.get_node("Launch")
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var o = game.pres.overlay
	game.start_practice("tutorial:4")
	for i in SETTLE:
		await physics_frame
	game.drill.won = true
	game.drill.done = true
	game.drill.last_result = "TUTORIAL COMPLETE"
	_stick(0.9)
	_stick(0.0)
	check(launch.pad_last, "a right-stick push marks the pad")
	await _freeze(game)
	var card: String = o.coaching_text.text
	check(o.picker_title.text == "TUTORIAL COMPLETE", "the finished card (%s)" % o.picker_title.text)
	check(card.contains("THE PAUSE MENU (START) GOES TO THE TRAINING GROUND") and not card.contains("BACKSPACE"),
		"pad: the card names the pause menu, not Backspace (%s)" % card.replace("\n", " / "))
	await capture("tutorial-complete-pad")

	var start := InputEventJoypadButton.new()
	start.button_index = JOY_BUTTON_START
	start.pressed = true
	root.push_input(start)
	for i in 3:
		await process_frame
	check(launch.menu_open() and paused, "pad Start opens the pause menu (offline pauses)")
	var labels := []
	var home: Button = null
	for b in launch._overlay.find_children("*", "Button", true, false):
		labels.append(b.text)
		if b.text == "TRAINING GROUND":
			home = b
	check(labels == ["RESUME", "CONTROLS", "TRAINING GROUND", "LEAVE MATCH", "QUIT TO DESKTOP"], "a drill's menu offers TRAINING GROUND (%s)" % [labels])
	await capture("pause-menu-training-ground")
	start.pressed = false
	root.push_input(start)

	if home != null:
		home.pressed.emit()
	game.set_physics_process(true)
	game.set_process(true)
	await process_frame
	check(not launch.menu_open() and not paused, "TRAINING GROUND closes the menu and unpauses")
	check(game.drill != null and game.drill.kind == "hub", "TRAINING GROUND loads the training ground (%s)" % (game.drill.kind if game.drill else "no drill"))
	await _settle_camera(game)
	await _freeze(game)
	card = o.coaching_text.text
	check(o.picker_title.text == "PICK A STATION" and card.contains("FROM ANY STATION, THE PAUSE MENU (START) BRINGS YOU BACK HERE")
		and not card.contains("BACKSPACE"), "pad: the hub card names the pause menu (%s)" % card.replace("\n", " / "))
	launch.open_overlay()
	await process_frame
	check(_button("LEAVE MATCH") != null and _button("TRAINING GROUND") == null, "no TRAINING GROUND on the training ground itself")
	launch._close_overlay()
	await process_frame
	await capture("training-ground-card-pad")
	launch.pad_last = false
	finish()

func _button(text: String) -> Button:
	for b in launch._overlay.find_children("*", "Button", true, false):
		if b.text == text:
			return b
	return null

func _stick(value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = JOY_AXIS_RIGHT_X
	e.axis_value = value
	root.push_input(e)

## Stop the main scene, sync and pause the views, clear the banner and refresh the HUD once.
func _freeze(game) -> void:
	game.set_physics_process(false)
	game.set_process(false)
	for i in 2:
		game._render()
		for view in game.views:
			view.interpolate(1.0)
			view.set_process(false)
			view.anim.pause()
		game.pres.overlay._text_t = 0.0
		game.pres.overlay.banner_t = 0.0
		game.pres.overlay.refresh(game, 0.0)
		await process_frame

## Wait until the follow camera has stopped moving (#124: no frame-count-dependent captures).
func _settle_camera(game) -> void:
	var last: Transform3D = game.camera.global_transform
	var still := 0
	for frame in 600:
		await process_frame
		var t: Transform3D = game.camera.global_transform
		still = 0 if t.origin.distance_to(last.origin) > 0.0001 or not t.basis.is_equal_approx(last.basis) else still + 1
		last = t
		if still >= 3 and frame >= 30:
			return
	check(false, "camera settled")
