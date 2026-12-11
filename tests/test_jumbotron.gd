extends "res://tests/test_case.gd"
## #135: match art, bounded team cells, status-only modes, and change-driven redraws.

const Board := preload("res://src/game/art/jumbotron.gd")
const Logos := preload("res://src/game/art/team_logos.gd")

func test_match_layout_fits_the_board_with_three_digit_scores() -> void:
	var board := Board.new()
	board._ready()
	board.show_match(["eclipse", "tycho"], [101, 108], "Q4 12:58", "4TH & GOAL")
	assert_eq(board.team_codes[0].text, "ECL")
	assert_eq(board.team_codes[1].text, "TYC")
	assert_eq(board.team_logos[0].texture, Logos.logo("eclipse"))
	assert_eq(board.team_logos[1].texture, Logos.logo("tycho"))
	assert_eq(board.scores[0].text, "101")
	assert_eq(board.scores[1].text, "108")
	assert_eq(board.clock.text, "Q4 12:58")
	assert_eq(board.situation.text, "4TH & GOAL")
	var display := Rect2(Vector2.ZERO, Vector2(board.size)).grow(-12)
	var rows := [board.brand, board.columns[0], board.columns[1], board.clock, board.situation]
	for i in rows.size():
		assert_true(display.encloses(rows[i].get_rect()), "row %d stays inside the display" % i)
		for j in range(i):
			assert_true(not rows[i].get_rect().intersects(rows[j].get_rect()), "rows %d and %d have their own space" % [i, j])
	for side in 2:
		var column := Rect2(Vector2.ZERO, board.columns[side].size)
		var cells := [board.team_logos[side], board.team_codes[side], board.scores[side]]
		for i in cells.size():
			assert_true(column.grow(-8).encloses(cells[i].get_rect()), "team %d cell %d has margin" % [side, i])
			for j in range(i):
				assert_true(not cells[i].get_rect().intersects(cells[j].get_rect()), "team %d cells %d and %d fit side by side" % [side, i, j])
	board.free()

func test_only_changed_display_state_requests_a_redraw() -> void:
	var board := Board.new()
	board._ready()
	var teams := ["helios", "nebula"]
	board.show_match(teams, [7, 0], "Q1 2:30", "1ST & 10")
	board.render_target_update_mode = SubViewport.UPDATE_DISABLED
	board.show_match(teams, [7, 0], "Q1 2:30", "1ST & 10")
	assert_eq(board.render_target_update_mode, SubViewport.UPDATE_DISABLED)
	board.show_match(teams, [7, 3], "Q1 2:29", "2ND & 10")
	assert_eq(board.render_target_update_mode, SubViewport.UPDATE_ONCE)
	board.show_message("PRIVATE MATCH LOBBY")
	assert_eq(board.message.text, "PRIVATE MATCH LOBBY")
	assert_true(board.message.visible and not board.match_rows.visible, "the lobby has only a title")
	board.render_target_update_mode = SubViewport.UPDATE_DISABLED
	board.show_message("PRIVATE MATCH LOBBY")
	assert_eq(board.render_target_update_mode, SubViewport.UPDATE_DISABLED)
	board.show_match(teams, [7, 3], "Q1 2:29", "2ND & 10")
	assert_true(board.match_rows.visible and not board.message.visible, "the match shows its scores and situation")
	assert_eq(board.render_target_update_mode, SubViewport.UPDATE_ONCE)
	board.free()
