extends "res://tests/test_case.gd"
## #870: the lobby label keeps ready marks attached and restores the match layout.

const StatusLabel := preload("res://src/game/match_status_label.gd")

func test_lobby_layout_wraps_and_restores_the_match_gutter() -> void:
	var label := StatusLabel.new()
	label.set_lobby_layout(true)
	assert_eq(label.autowrap_mode, TextServer.AUTOWRAP_WORD_SMART)
	assert_eq(label.get_anchor(SIDE_RIGHT), 1.0)
	assert_eq(label.offset_right, -StatusLabel.GUTTER)
	label.set_lobby_layout(false)
	assert_eq(label.autowrap_mode, TextServer.AUTOWRAP_OFF)
	assert_eq(label.get_anchor(SIDE_RIGHT), 0.0)
	assert_eq(label.position, Vector2(StatusLabel.GUTTER, StatusLabel.GUTTER))
	label.free()

func test_ready_marks_stay_with_names_across_hud_updates() -> void:
	var label := StatusLabel.new()
	var lobby_text := "Coach ✓, Receiver"
	var displayed := "Coach\u00a0✓, Receiver"
	label.show_lobby(lobby_text)
	assert_eq(label.text, displayed)
	label.text = "Match"
	label.show_lobby(lobby_text)
	assert_eq(label.text, displayed, "reopening the same lobby restores its text")
	label.free()
