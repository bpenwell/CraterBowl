extends "res://tests/visual/harness.gd"
## #147: the training ground has no match, so no match scoreboard. The jumbotron shows the
## drill's title instead of HELIOS 0 NEBULA 0 and a frozen game clock, and the scorebug hides
## the team score cells and game clock so the drill's own line (FREE ROAM, a station's
## streak or race) gets the whole row. #631: every drill's widest realistic line then fits
## the fixed-width bug with the movement meters on a 1280 px screen. #630: holding Tab (main's
## real input handler) opens the drill's own board, its title over its line, with no team names,
## score, possession or team logos. Back in a match, the score cells, clock, match jumbotron and
## match Tab board come back. Captures `training-ground-scoreboard`, `training-ground-tab-board`.

## Drill state that gives each kind its widest realistic scorebug line (#631 measured 416-512 px).
const WIDEST := {
	"passing": {"successes": 13, "reps": 15, "streak": 12, "best_streak": 15},
	"tackling": {"successes": 13, "reps": 15, "streak": 12, "best_streak": 15},
	"field": {"points": 88, "hits": 15, "throws": 19, "dash_last": 4.85},
	"scrimmage": {},
	"blocking": {"level": 3, "successes": 12, "reps": 15, "streak": 12, "best_streak": 15},
	"catching": {"level": 3, "successes": 12, "reps": 15, "session_t": 83.4},
	"duel": {"score": [14, 14], "session_t": 583.4},   # 1v1 Catching (#23)
	"tutorial": {"step": 0},   # #24: step 1 has the longest name (MOVE AND SPRINT)
}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	var overlay = game.pres.overlay
	game.pov_enabled = false   # follow camera: the jumbotron is in frame (the passer POV hides it behind a portal sign)
	game.start_practice("hub")
	await _settle_camera(game)   # behind the player at the spawn, zoom eased in
	await _refresh(overlay)
	check(game.drill != null and game.drill.kind == "hub", "training ground loaded")
	_check_drill(game, overlay)
	check(overlay.down_l.text == "FREE ROAM", "hub line is FREE ROAM (%s)" % overlay.down_l.text)
	check(overlay.mode_l.text == "TRAINING GROUND", "details row names the training ground (%s)" % overlay.mode_l.text)
	await capture("training-ground-scoreboard")

	# #630: holding Tab (the real input handler) opens the drill's own board, not the match board.
	_tab(game, true)
	await _refresh(overlay)
	var board: String = overlay.scoreboard_label.text
	check(overlay.scoreboard.is_visible_in_tree() and board == "TRAINING GROUND\nFREE ROAM",
		"hub: Tab board is the title + FREE ROAM, no score or possession (%s)" % board.replace("\n", " / "))
	_check_board(game, overlay)
	await capture("training-ground-tab-board")
	_tab(game, false)
	await _refresh(overlay)
	check(not overlay.scoreboard.visible, "hub: releasing Tab hides the board")

	for kind in WIDEST:
		game.start_practice(kind)
		for field in WIDEST[kind]:
			game.drill.set(field, WIDEST[kind][field])
		_tab(game, true)   # configure() drops the hold
		await _refresh(overlay)
		check(game.drill.kind == kind, "%s drill loaded" % kind)
		_check_drill(game, overlay)
		_check_board(game, overlay)

	# Back to a match: the score cells, game clock, match jumbotron and match Tab board return.
	game.configure(7)
	game.series.start(0, 30.0)
	_tab(game, true)
	await _refresh(overlay)
	var match_board: String = overlay.scoreboard_label.text
	check(match_board.begins_with("7v7 CLASSIC\nHELIOS     0 – 0     NEBULA\n") and match_board.ends_with(" possession"),
		"match: Tab board shows the score and possession (%s)" % match_board.replace("\n", " / "))
	for logo in overlay.board_logo:
		check(logo.is_visible_in_tree(), "match: Tab board logos are back")
	check(game.drill == null, "match configured")
	for t in 2:
		check(overlay.team_score[t].is_visible_in_tree() and overlay.timeout_meters[t].is_visible_in_tree(), "match: team %d score cell is back" % t)
	check(overlay.clock_l.is_visible_in_tree() and overlay.clock_l.text == game.series.clock.label(), "match: game clock is back (%s)" % overlay.clock_l.text)
	var jumbo = game.pres.stadium.jumbotron
	check(jumbo.match_rows.is_visible_in_tree() and not jumbo.message.visible, "match: jumbotron shows match rows")
	check(jumbo.team_codes[0].text == "HEL" and jumbo.team_codes[1].text == "NEB"
		and jumbo.scores[0].text == "0" and jumbo.scores[1].text == "0", "match: jumbotron shows both teams at zero")
	finish()

## Jumbotron: the drill title. Scorebug: only the drill line on its top row, centered, at the
## fixed width, with the movement meters still on screen to its left.
func _check_drill(game, overlay) -> void:
	var kind: String = game.drill.kind
	var jumbo = game.pres.stadium.jumbotron
	check(jumbo.message.is_visible_in_tree() and jumbo.message.text == game.drill.title()
		and not jumbo.match_rows.visible, "%s: jumbotron shows only %s" % [kind, game.drill.title()])
	for t in 2:
		check(not overlay.team_score[t].is_visible_in_tree() and not overlay._abbr_l[t].is_visible_in_tree(), "%s: team %d score cell hidden" % [kind, t])
	check(not overlay.clock_l.is_visible_in_tree(), "%s: no game clock cell" % kind)
	# First "  " slice only: the catching race clock ticks between the 20 Hz refresh and this check.
	var line: String = game.drill.label()
	check(overlay.down_l.is_visible_in_tree() and overlay.down_l.text.get_slice("  ", 0) == line.get_slice("  ", 0),
		"%s: drill line on the bug (%s, %.0f px)" % [kind, overlay.down_l.text, overlay.down_l.get_minimum_size().x])
	var bug: Rect2 = overlay.bug.get_global_rect()
	check(is_equal_approx(bug.size.x, overlay.BUG_W), "%s: scorebug keeps its fixed %d px width (%.1f)" % [kind, overlay.BUG_W, bug.size.x])
	check(absf(overlay.down_l.get_global_rect().get_center().x - bug.get_center().x) < 2.0, "%s: drill line spans the bug's row (centered)" % kind)
	var meters: Rect2 = overlay.me_panel.get_global_rect()
	var vp := root.get_visible_rect()
	check(vp.encloses(bug) and vp.encloses(meters) and meters.end.x <= bug.position.x,
		"%s: bug and movement meters fit the %.0f px screen (meters at x=%.0f)" % [kind, vp.size.x, meters.position.x])

## Tab held (#630): the board is the bug's title line over the drill line, with no team names,
## score, possession or team logos. Both lines come from the same refresh, so the race clock matches.
func _check_board(game, overlay) -> void:
	var kind: String = game.drill.kind
	var board: String = overlay.scoreboard_label.text
	check(overlay.scoreboard.is_visible_in_tree() and board == "%s\n%s" % [overlay.mode_l.text, overlay.down_l.text],
		"%s: Tab board is the drill title + line (%s)" % [kind, board.replace("\n", " / ")])
	check(not ("HELIOS" in board or "NEBULA" in board or "possession" in board), "%s: Tab board has no teams, score or possession" % kind)
	for logo in overlay.board_logo:
		check(not logo.is_visible_in_tree(), "%s: Tab board shows no team logos" % kind)

## Hold or release Tab through main's real input handler (as team_logos_test.gd does).
func _tab(game, pressed: bool) -> void:
	var tab := InputEventKey.new()
	tab.keycode = KEY_TAB
	tab.pressed = pressed
	game._input(tab)

## Refresh the scorebug text now (it updates at TEXT_HZ), expire any drill banner, and let it lay out.
func _refresh(overlay) -> void:
	overlay._text_t = 0.0
	overlay.banner_t = 0.0
	for frame in 5:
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
		if still >= 3 and frame >= 30:   # 30: past the first placement after the drill loads
			print("VISUAL INFO camera settled after %d frames" % frame)
			return
	check(false, "camera settled")
