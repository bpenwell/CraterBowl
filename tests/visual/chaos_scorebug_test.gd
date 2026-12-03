extends "res://tests/visual/harness.gd"
## #604: Chaosball's down cell. Presnap is where the cell has the least room (the play clock is
## up). At 88-88, Q4 0:40 and PLAY :40 with a two-digit streak, the bug keeps BUG_W and the
## movement meters stay on a 1280 px screen. The cell reads `STREAK n`; the TD value is on the
## Tab board (`STREAK n  ·  TD v` was ~200 px and grew the bug to ~810 px). Sim frozen
## (physics off) and the camera settled, so the capture is exact state.

var game
var overlay

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.auto_replay = false
	game.opening_kickoff = false
	game.toss_cutscene = false
	game.configure(3, "", "chaosball")
	game.set_physics_process(false)
	overlay = game.pres.overlay
	var series = game.series
	var w = game.world
	series.score = [88, 88]
	series.clock.quarter = 4
	series.clock.remaining = 40.0
	series.clock.play_clock = 40.0
	await _refresh()
	check(w.is_chaos() and w.phase == w.Phase.PRESNAP and overlay.play_clock_l.text == "PLAY :40", "chaos presnap with the play clock up (%s)" % overlay.play_clock_l.text)
	check(overlay.down_l.text == "STREAK 0", "a possession starts at STREAK 0 (%s)" % overlay.down_l.text)
	_check_width("STREAK 0")

	# Real presnaps reset the streak; force two digits for the cell's widest realistic text.
	w.streak = 12
	await _refresh()
	check(overlay.down_l.text == "STREAK 12", "the cell shows the two-digit streak (%s)" % overlay.down_l.text)
	_check_width("STREAK 12")
	var vp := root.get_visible_rect()
	var meters: Rect2 = overlay.me_panel.get_global_rect()
	check(vp.size.x == 1280.0 and vp.encloses(overlay.bug.get_global_rect()) and vp.encloses(meters),
		"scorebug and movement meters fit a 1280 px screen (meters at x=%.0f)" % meters.position.x)
	check(meters.end.x <= overlay.bug.get_global_rect().position.x, "movement meters sit left of the scorebug")
	await _settle_camera()
	overlay.banner_t = 0.0   # #331: the Q4 jump fires a timed SWITCH ENDS banner; expire it, don't wait out wall time
	await _refresh()
	check(not overlay.banner.visible, "capture has no timed SWITCH ENDS banner")
	await capture("chaos-scorebug-presnap")

	game.scoreboard_held = true
	await _refresh()
	check(overlay.scoreboard_label.text.contains("STREAK 12  ·  TD 7"), "the Tab board keeps the TD value (%s)" % overlay.scoreboard_label.text.get_slice("\n", 2))
	game.scoreboard_held = false

	# Live, the play clock cell hides and the cell gets its slack; the width doesn't move.
	w.phase = w.Phase.LIVE
	await _refresh()
	check(not overlay.play_clock_l.visible, "live play hides the play clock")
	_check_width("live STREAK 12")
	finish()

func _check_width(what: String) -> void:
	check(is_equal_approx(overlay.bug.size.x, overlay.BUG_W), "%s keeps the fixed %d px width (%.1f)" % [what, overlay.BUG_W, overlay.bug.size.x])

## Sim frozen: let the overlay text (10-20 Hz) and layout settle.
func _refresh() -> void:
	for frame in 30:
		await process_frame

func _settle_camera() -> void:
	var last: Vector3 = game.camera.global_position
	for frame in 240:
		await process_frame
		var still: bool = game.camera.global_position.distance_to(last) < 0.0001
		last = game.camera.global_position
		if still:
			break
