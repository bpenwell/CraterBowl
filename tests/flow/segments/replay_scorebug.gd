extends "res://tests/flow/segment.gd"
## #730: opening, pausing, stepping and leaving through real replay keys selects the right scorebug.
const Fixture := preload("res://tests/fixtures/replay_scorebug.gd")

func setup() -> void:
	Fixture.record(main)

func steps() -> Array:
	return [
		[1, func():
			flow._key(KEY_V)
			flow._key(KEY_SPACE)
			check(main.replay_active and main.replay.paused, "V opens the recorded play and Space pauses it")],
		[8, func():
			_expect("3", "7", 0, "2ND & 6", Vector2(20.0, 26.0) / Fixture.FIELD_LENGTH)
			check(not main.pres.overlay.clock_l.visible and not main.pres.overlay.timeout_meters[0].visible,
				"the replay does not show unrecorded clocks or timeouts")
			flow._key(KEY_PERIOD)],
		[10, func():
			_expect("3", "13", 1, "1ST & 10", Vector2(28.0, 38.0) / Fixture.FIELD_LENGTH)
			flow._key(KEY_COMMA)],
		[12, func():
			_expect("3", "7", 0, "2ND & 6", Vector2(20.0, 26.0) / Fixture.FIELD_LENGTH)
			flow._key(KEY_V)],
		[14, func():
			check(not main.replay_active, "V closes the replay")
			_expect("10", "13", 0, "3RD & 4", Vector2(43.0, 47.0) / Fixture.FIELD_LENGTH)
			check(main.pres.overlay.clock_l.visible and main.pres.overlay.timeout_meters[0].visible,
				"live clock and timeout meter return with the live score")],
	]

func _expect(home: String, away: String, possession: int, down: String, marks: Vector2) -> void:
	var o = main.pres.overlay
	check(o.bug.visible and o.team_score[0].text == home and o.team_score[1].text == away,
		"scorebug reads %s–%s (shown %s–%s)" % [home, away, o.team_score[0].text, o.team_score[1].text])
	check(o.poss[possession].modulate.a == 1.0 and o.poss[1 - possession].modulate.a == 0.0,
		"possession belongs to team %d" % possession)
	check(o.down_l.text == down and o.field_strip.visible and o.field_marks.is_equal_approx(marks),
		"down and chains read %s at %s (shown %s at %s)" % [down, marks, o.down_l.text, o.field_marks])
