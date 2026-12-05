extends "res://tests/test_case.gd"
## #620: contact cues keep their anchor unless they would overlap a placed cue.

const Layout := preload("res://src/game/contact_cue_layout.gd")

func test_cue_keeps_its_anchor_when_clear() -> void:
	var placed: Array[Rect2] = [Rect2(40, 60, 70, 18)]
	assert_eq(Layout.clear_y(Rect2(0, 62, 30, 18), placed, placed.size()), 62.0)

func test_cue_clears_a_stack_of_overlapping_labels() -> void:
	var placed: Array[Rect2] = [Rect2(40, 60, 70, 18), Rect2(50, 39, 30, 15)]
	var cue := Rect2(64, 62, 38, 18)
	cue.position.y = Layout.clear_y(cue, placed, placed.size())
	assert_eq(cue.position.y, 17.0)
	for previous in placed:
		assert_true(not cue.intersects(previous), "both cue texts have room")
