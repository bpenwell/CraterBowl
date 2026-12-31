extends "res://tests/visual/harness.gd"
## Guided tutorial (#24, src/sim/tutorial.gd). `tutorial-offer`: a first launch's Continue fills the
## welcome panel with the tutorial offer, Play the tutorial focused, Skip beside it, the header
## already showing the new name.
## `tutorial-step-1-move` … `tutorial-step-5-block`: each step's prompt as the player sees it, the
## coaching card with the bound keys filled in (W A S D, SHIFT, SPACE, J, F, RIGHT MOUSE), the status
## pill, the scorebug line and the step's world (the catch step's ring). `tutorial-step-3-throw-pad`:
## the throw card after a pad press (L-STICK, R-STICK, A, RT). `tutorial-complete`: the last card.
## Reproducible: each step runs a fixed SETTLE physics frames from its start with no input (the
## camera eases by frame count under --fixed-fps), then the main scene stops, the views sync and
## pause, and the step's opening banner is cleared.

const SETTLE := 60
const STEPS := ["move", "catch", "throw", "tackle", "block"]
## A line each step's card must show (keyboard and mouse).
const KEYS := ["MOVE WITH W A S D", "RUN TO THE RING WITH W A S D", "HOLD J TO CHARGE", "F DIVES TO TACKLE", "HOLD RIGHT MOUSE"]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var launch = root.get_node("Launch")
	var menu = preload("res://scenes/menu.tscn").instantiate()
	menu.set_meta("force_menu", true)
	root.add_child(menu)
	current_scene = menu
	await process_frame
	check(menu.current == "welcome" and not launch.settings.tutorial_done, "a fresh profile starts on the welcome screen")
	menu.content.find_child("NameEdit", true, false).text = "Ace"
	_button(menu, "Continue").pressed.emit()
	for i in 40:
		await process_frame
	var play := _button(menu, "Play the tutorial")
	check(play != null and play.has_focus() and _button(menu, "Skip") != null, "the offer: Play the tutorial (focused) or Skip")
	check(not menu.play_cluster.visible, "no PLAY button behind the offer")
	check(menu.profile_name.text == "ACE", "the header shows the name just picked (%s)" % menu.profile_name.text)
	await capture("tutorial-offer")
	menu.queue_free()
	await process_frame

	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var o = game.pres.overlay
	for n in STEPS.size():
		await _step(game, n)
		check(game.drill.kind == "tutorial" and game.drill.step == n, "step %d loaded" % (n + 1))
		check(o.picker_title.text == "STEP %d OF 5 · %s" % [n + 1, game.drill.NAMES[STEPS[n]]], "card title (%s)" % o.picker_title.text)
		check(o.coaching_text.text.contains(KEYS[n]) and not o.coaching_text.text.contains("{"),
			"card names the bound keys (%s)" % o.coaching_text.text.replace("\n", " / "))
		check(o.down_l.text.begins_with("TUTORIAL  STEP %d / 5" % (n + 1)), "scorebug line (%s)" % o.down_l.text)
		check(o.mode_l.text == "TUTORIAL", "HUD title (%s)" % o.mode_l.text)
		check(o.status_l.text != "" and not o.status_l.text.contains("{"), "status pill (%s)" % o.status_l.text)
		await capture("tutorial-step-%d-%s" % [n + 1, STEPS[n]])

	launch.pad_last = true   # what a pad press does (Launch, #309)
	await _step(game, 2)
	check(o.coaching_text.text.contains("AIM WITH R-STICK") and o.coaching_text.text.contains("HOLD RT")
		and o.coaching_text.text.contains("A SNAPS"), "pad: the card names the pad inputs (%s)" % o.coaching_text.text.replace("\n", " / "))
	check(o.status_l.text == "A TO SNAP", "pad status (%s)" % o.status_l.text)
	await capture("tutorial-step-3-throw-pad")
	launch.pad_last = false

	await _step(game, 4)
	game.drill.won = true
	game.drill.done = true
	game.drill.last_result = "TUTORIAL COMPLETE"
	await _freeze(game)
	check(o.picker_title.text == "TUTORIAL COMPLETE" and o.status_l.text == "TUTORIAL COMPLETE", "the finished card (%s / %s)" % [o.picker_title.text, o.status_l.text])
	await capture("tutorial-complete")
	finish()

## Load step n, let it run SETTLE frames, then freeze it.
func _step(game, n: int) -> void:
	game.set_physics_process(true)
	game.set_process(true)
	game.start_practice("tutorial" if n == 0 else "tutorial:%d" % n)
	for i in SETTLE:
		await physics_frame
	await _freeze(game)

## Stop the main scene, sync and pause the views, clear the step banner and refresh the HUD once.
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

func _button(menu, text: String) -> Button:
	for n in menu.content.find_children("*", "Button", true, false):
		if n.text.to_upper() == text.to_upper():
			return n
	return null
