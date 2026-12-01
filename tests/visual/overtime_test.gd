extends "res://tests/visual/harness.gd"
## #16: sudden-death overtime on the HUD. Captures the start of OT after a 14-14 Q4
## (OVERTIME / SUDDEN DEATH banner, scorebug "OT 2:00") and the end after the first OT
## score (scorebug "FINAL/OT", 20-14).

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	var series = game.series
	series.clock.quarter_length = 120.0
	series.start(1, 40.0)
	series.score = [14, 14]
	series.clock.quarter = 4
	game.set_controlled(game.my_id)
	await _refresh(30)   # let the Q4 SWITCH ENDS banner from the start() above run out

	series.clock.remaining = 0.0
	series.last_result = {"type": "incomplete"}
	var out: Dictionary = series.next_play()
	await _refresh(8)
	var ov = game.pres.overlay
	check(out.get("outcome", "") == "overtime", "tied Q4 -> overtime (%s)" % out.get("outcome", ""))
	check(series.clock.label() == "OT 2:00", "OT clock (%s)" % series.clock.label())
	check(ov.clock_l.text == "OT 2:00", "scorebug OT (%s)" % ov.clock_l.text)
	check(ov.banner.visible and ov.banner.text == "OVERTIME" and ov.banner_sub.text == "SUDDEN DEATH", "OVERTIME banner")
	await capture("overtime-start")

	game.world.kicked = true
	game.world.phase = game.World.Phase.DEAD
	series.last_result = {"type": "touchback", "spot": series.goal() + 5.0, "team": game.world.offense_team}
	series.next_play()
	game.world.phase = game.World.Phase.DEAD
	series.last_result = {"type": "touchdown", "team": series.downs.offense_team, "points": 6}
	out = series.next_play()
	await _refresh(160)   # the OVERTIME banner (2.4 s) has gone
	check(series.is_final() and out.get("overtime", false), "first OT score ends the game")
	check(ov.clock_l.text == "FINAL/OT", "scorebug FINAL/OT (%s)" % ov.clock_l.text)
	await capture("overtime-final")
	finish()

func _refresh(frames: int) -> void:
	for frame in frames:
		await process_frame
