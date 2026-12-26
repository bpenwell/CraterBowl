extends "res://tests/test_case.gd"
## #504: name tags fade with distance and keep the carrier clear, including the text outline.

const Layout := preload("res://src/game/nameplate_layout.gd")

func test_distance_fade_starts_full_and_ends_hidden() -> void:
	assert_eq(Layout.alpha_at(Layout.FADE_START), 1.0)
	var middle := (Layout.FADE_START + Layout.FADE_END) * 0.5
	assert_near(Layout.alpha_at(middle), 0.5, 0.001)
	assert_eq(Layout.alpha_at(Layout.FADE_END), 0.0)
	assert_eq(Layout.alpha_at(Layout.FADE_END + 8.0), 0.0)

func test_tag_stays_above_anchor_and_clears_the_carrier() -> void:
	var viewport := Rect2(0, 0, 640, 360)
	var carrier := Rect2(100, 66, 35, 58)
	var size := Vector2(40, 18)
	var over_carrier := Layout.tag_rect(Vector2(120, 74), size)
	assert_eq(over_carrier, Rect2(100, 56, 40, 18), "centered horizontally and lifted above the anchor")
	assert_true(not Layout.can_show(over_carrier, carrier, viewport), "text crossing the carrier is hidden")
	var outline_touches := Layout.tag_rect(Vector2(120, 65), size)
	assert_true(not Layout.can_show(outline_touches, carrier, viewport), "the outline must clear the carrier too")
	var above_carrier := Layout.tag_rect(Vector2(120, 58), size)
	assert_true(Layout.can_show(above_carrier, carrier, viewport), "an unobstructed tag still shows")
	assert_true(not Layout.can_show(Layout.tag_rect(Vector2(2, 58), size), carrier, viewport), "do not cut a tag at the screen edge")

func test_name_clears_the_contact_cue_and_returns_when_it_expires() -> void:
	var anchor := Rect2(100, 80, 40, 16)
	var cue := Rect2(112, 80, 45, 26)
	var occupied: Array[Rect2] = [cue]
	var raised := Layout.clear_placed(anchor, occupied, 1)
	assert_eq(raised.position.x, anchor.position.x, "keep the name above the athlete")
	assert_true(raised.position.y < anchor.position.y)
	assert_true(not raised.grow(Layout.OUTLINE).intersects(cue), "reserve room for the outline")
	assert_eq(Layout.clear_placed(anchor, occupied, 0), anchor, "an expired cue leaves the name at its anchor")

func test_name_clears_both_the_leverage_bar_and_cue() -> void:
	var anchor := Rect2(100, 100, 40, 16)
	var bar := Rect2(96, 105, 48, 8)
	var cue := Rect2(106, 77, 30, 18)
	var occupied: Array[Rect2] = [cue, bar]
	var raised := Layout.clear_placed(anchor, occupied, occupied.size()).grow(Layout.OUTLINE)
	assert_true(not raised.intersects(bar), "the name clears the leverage bar")
	assert_true(not raised.intersects(cue), "moving above the bar also clears the cue above it")

func test_unheld_ball_does_not_create_a_screen_obstacle() -> void:
	assert_true(Layout.can_show(Rect2(30, 30, 40, 18), Rect2(), Rect2(0, 0, 640, 360)))
