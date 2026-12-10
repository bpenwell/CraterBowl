extends "res://tests/visual/harness.gd"
## #779: the FINAL text HUD (top-left) ends on its own summary line; the live Yard/Speed/Stamina
## readout is not appended to it.

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	game.toss_cutscene = false
	var series = game.series
	series.start(0, 30.0)
	game.set_controlled(game.my_id)
	series.score = [7, 0]
	series.clock.quarter = 4
	series.clock.remaining = 0.0
	game.world.phase = game.World.Phase.DEAD
	series.last_result = {"type": "incomplete"}
	series.next_play()   # Q4 is out with a leader: the real final whistle, awards lines included
	game.summary_lines = ["You QB: 1/1, 42 yds, 1 TD"]
	for frame in 160:   # banners and camera easing settle
		await process_frame
	var text: String = game.hud.text
	check(series.is_final() and text.begins_with("FINAL: HOME 7 - AWAY 0  HOME WINS"), "FINAL HUD (%s)" % text)
	check(text.find("You QB: 1/1") >= 0, "FINAL HUD shows the summary lines")
	check(text.find("Yard:") < 0 and text.find("Stamina:") < 0, "no movement readout at FINAL (%s)" % text)
	await capture("final-hud")
	finish()
