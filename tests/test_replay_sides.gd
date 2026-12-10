extends "res://tests/test_case.gd"
## #625: recorded sides follow the play cursor and use the period in the recorded clock.

const Replay := preload("res://src/sim/replay.gd")
const ReplaySides := preload("res://src/game/replay_sides.gd")

func test_recorded_sides_follow_turnovers_and_quarters() -> void:
	var replay := Replay.new()
	replay.plays = [
		{"start": 2, "off": 0, "context": "Q2 1:12, 3rd & 4"},
		{"start": 6, "off": 1, "context": "Q2 1:05, 1st & 10"},
		{"start": 10, "off": 1, "context": "Q3 2:30, 1st & 10"},
		{"start": 12, "off": 1, "context": "OT 2:15, 2nd & 6"},
	]
	var sides := ReplaySides.new()
	for expected in [[0, -1, -1], [4, 0, 1], [8, 1, 0], [11, 1, 1], [13, 1, 1], [4, 0, 1]]:
		replay.time = float(expected[0])
		sides.update(replay)
		assert_eq([sides.offense, sides.field_end], expected.slice(1), "the play cursor controls offense and field paint")

func test_missing_replay_context_falls_back_per_field() -> void:
	var replay := Replay.new()
	replay.plays = [{"start": 0, "off": 0}, {"start": 2}]
	var sides := ReplaySides.new()
	sides.update(replay)
	assert_eq([sides.offense, sides.field_end], [0, -1], "known offense still supplies player builds")
	replay.time = 3.0
	sides.update(replay)
	assert_eq([sides.offense, sides.field_end], [-1, -1], "old footage retains live styling defaults")
