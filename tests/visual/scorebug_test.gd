extends "res://tests/visual/harness.gd"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var game = preload("res://scenes/main.tscn").instantiate()
	root.add_child(game)
	current_scene = game
	game.auto_next = false
	game.opening_kickoff = false
	game.toss_cutscene = false   # these captures are about the HUD; the #129 cutscene has coin_toss_test.gd
	var series = game.series
	series.start(0, 30.0)
	game.set_controlled(game.my_id)
	series.downs.apply({"type": "tackle", "spot": 34.0})
	series._setup_formation()
	series.clock.quarter = 4
	series.clock.remaining = 125.0
	check(series.clock.spend_timeout(0), "Helios can spend a timeout")
	series.clock.play_clock = 12.0
	var overlay = game.pres.overlay
	await _refresh()
	check(overlay.bug.is_visible_in_tree(), "match shows the scorebug")
	check(overlay.poss[0].modulate.a == 1.0 and overlay.poss[1].modulate.a == 0.0, "Helios possession is marked")
	check(overlay.clock_l.text == "Q4 2:05" and overlay.play_clock_l.text == "PLAY :12", "period, game time and play clock")
	check(overlay.timeout_meters[0].left == 2 and overlay.timeout_meters[1].left == 3 and overlay.timeout_meters[0].limit == 3, "both teams' timeouts (#133 meters)")
	check(overlay.down_l.text == "2ND & 6" and overlay.spot_l.text == "HEL 34", "down, distance and named territory")
	check(overlay.mode_l.text == "" and not overlay.mode_l.visible, "no mode line in a match (#131: it is on the Tab board)")
	check(overlay.field_strip.is_visible_in_tree() and overlay.field_marks.is_equal_approx(Vector2(0.34, 0.4)), "field strip tracks LOS and line to gain")
	check(root.get_visible_rect().encloses(overlay.bug.get_global_rect()), "scorebug fits the viewport")
	check(not overlay.bug.get_global_rect().intersects(overlay.me_panel.get_global_rect()), "scorebug clears the movement meter")
	root.get_camera_3d().h_offset = port_rng.randf_range(-0.05, 0.05)   # TEMP PLANT #320: must turn the repro gate red
	await capture("scorebug-scrimmage")

	# #413: a two-digit score keeps >= 8 px of air from the team code, whatever its first digit.
	# Teko's digits overhang their box and HEL's L ends ~2 px short of its own, so sweep 11..99
	# and measure the lit columns between code and score in each drawn frame. The bug is
	# see-through and its timeout bars run under the score's left edge (a hollow bar's outline
	# is light gray), so for the sweep the panel goes opaque and the bars fade: only glyphs left.
	var panel: StyleBoxFlat = overlay.bug.get_theme_stylebox("panel")
	var see_through := panel.bg_color
	panel.bg_color.a = 1.0
	for m in overlay.timeout_meters:
		m.modulate.a = 0.0
	var tightest := [INF, 0]
	for d in range(1, 10):
		series.score = [d * 11, d * 11]
		await _draw_text(overlay)
		var img := root.get_texture().get_image()
		for t in 2:
			var gap := _ink_gap(img, overlay, t)
			if gap < tightest[0]:
				tightest = [gap, d * 11]
	check(tightest[0] >= 8, "two-digit scores keep >= 8 px from the team code (tightest %d px, at %d)" % tightest)
	panel.bg_color = see_through
	for m in overlay.timeout_meters:
		m.modulate.a = 1.0
	series.score = [33, 38]
	await _draw_text(overlay)
	check(overlay.team_score[0].text == "33" and overlay.team_score[1].text == "38", "the bug shows both two-digit scores")
	check(is_equal_approx(overlay.bug.size.x, overlay.BUG_W), "two-digit scores keep the fixed %d px width (%.1f)" % [overlay.BUG_W, overlay.bug.size.x])
	await capture("scorebug-two-digit")

	# #600: the widest state (two-digit scores, the widest clock, the play clock up, 4TH & GOAL)
	# keeps BUG_W with the movement meters still on screen, and the clock cells are sized to
	# their widest text, so neither clock moves the row while it counts.
	series.score = [88, 88]
	series.downs.down = 4
	series.downs.los = series.downs.goal - 5.0
	series.downs.first_down_y = series.downs.goal
	var down_rect := Rect2()
	for t in [[125.0, 11], [44.0, 25], [11.0, 1], [40.0, 40]]:
		series.clock.remaining = t[0]
		series.clock.play_clock = t[1]
		await _draw_text(overlay)
		var row := "%s | %s | %s" % [overlay.clock_l.text, overlay.down_l.text, overlay.play_clock_l.text]
		check(overlay.down_l.text == "4TH & GOAL" and overlay.play_clock_l.visible, "widest down text with the play clock up (%s)" % row)
		check(is_equal_approx(overlay.bug.size.x, overlay.BUG_W), "%s keeps the fixed %d px width (%.1f)" % [row, overlay.BUG_W, overlay.bug.size.x])
		check(down_rect == Rect2() or overlay.down_l.get_global_rect() == down_rect, "%s: the down cell doesn't move as the clocks count" % row)
		down_rect = overlay.down_l.get_global_rect()
	check(overlay.clock_l.text == "Q4 0:40" and overlay.play_clock_l.text == "PLAY :40", "capture shows the widest clocks")
	var vp := root.get_visible_rect()
	var meters: Rect2 = overlay.me_panel.get_global_rect()
	check(vp.size.x == 1280.0 and vp.encloses(overlay.bug.get_global_rect()) and vp.encloses(meters), "scorebug and movement meters fit a 1280 px screen (meters at x=%.0f)" % meters.position.x)
	check(meters.end.x <= overlay.bug.get_global_rect().position.x, "movement meters still sit left of the scorebug")
	await capture("scorebug-widest")
	series.score = [0, 0]

	series.start_match(0, false)
	series.choose_toss(series.toss_winner, "receive")   # #129: bots pick after the coin lands; skip ahead
	# #331: the Q4 jump above fired a 2.4 s SWITCH ENDS banner that would outlive these few frames.
	# A real new match starts long after it fades, so expire it rather than wait out wall time.
	overlay.banner_t = 0.0
	await _refresh()
	check(overlay.down_l.text == "" and not overlay.field_strip.visible, "kickoffs: no KICKOFF chip (#131) and no line-to-gain strip")
	check(not overlay.banner.visible and not overlay.banner_sub.visible, "kickoff capture has no stale SWITCH ENDS banner (#331)")
	await capture("scorebug-kickoff")

	series.start(1)
	series.last_result = {"type": "touchdown", "team": 1, "points": 6}
	series.next_play()
	await _refresh()
	check(overlay.down_l.text == "TRY FOR 1" and not overlay.field_strip.visible, "tries hide the line-to-gain strip")
	await capture("scorebug-try")

	# #485: at the final whistle the down cell empties next to FINAL (it kept the last down & distance).
	series.start(0, 30.0)
	series.downs.apply({"type": "tackle", "spot": 34.0})
	series.clock.final = true
	check(series.is_final(), "the match is over")
	await _refresh()
	check(overlay.clock_l.text == "FINAL" and overlay.down_l.text == "", "FINAL: no stale down & distance (%s)" % overlay.down_l.text)
	check(not overlay.field_strip.visible, "FINAL: no line-to-gain strip")
	check(not game.hot_route.pill.visible and game.route_mesh.get_surface_count() == 0, "FINAL: no hot-route prompt or route art (#788)")
	game.scoreboard_held = true
	await _refresh()
	check(overlay.scoreboard_label.text.find("GAME OVER") >= 0 and overlay.scoreboard_label.text.find("2ND") < 0,
		"the Tab board says the game is over, not a down")
	game.scoreboard_held = false
	await _refresh()
	await capture("scorebug-final")
	finish()

func _refresh() -> void:
	for frame in 5:
		await process_frame

## Refresh the scorebug text now (it updates at TEXT_HZ, not every frame), then wait for a draw.
func _draw_text(overlay) -> void:
	overlay._text_t = 0.0
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw

## Unlit columns between team `t`'s code and its score in `img` (#413): the code's last lit
## column on its own rows to the score's first one right of the code's box, on the score's rows.
## Both are clipped to the team's cell (Teko's tall line boxes reach the details row below).
func _ink_gap(img: Image, overlay, t: int) -> int:
	var cell: Rect2 = overlay.team_score[t].get_parent().get_global_rect()
	var code: Rect2 = overlay._abbr_l[t].get_global_rect().intersection(cell)
	var score: Rect2 = overlay.team_score[t].get_global_rect().intersection(cell)
	var last := -1
	for x in range(int(code.position.x), int(code.end.x) + 1):
		if _lit(img, x, code):
			last = x
	for x in range(int(code.end.x) + 1, int(score.end.x)):
		if _lit(img, x, score):
			return x - last - 1
	return -1

## Near-white text in column `x` within `rows`; the panel and text shadow are dark.
func _lit(img: Image, x: int, rows: Rect2) -> bool:
	for y in range(int(rows.position.y), int(rows.end.y)):
		var c := img.get_pixel(x, y)
		if minf(c.r, minf(c.g, c.b)) > 0.55:
			return true
	return false
