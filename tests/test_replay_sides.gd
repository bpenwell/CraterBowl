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

## #991: a pre-snap frame belongs to the play lining up, so it takes the next play's offense and period,
## before the first snap and after a change of possession alike. None to come: live defaults.
func test_presnap_frames_take_the_next_play() -> void:
	var replay := Replay.new()
	for phase in [0, 0, 1, 1, 2, 0, 0, 1, 1, 2, 0]:   # World.Phase: 0 pre-snap, 1 live, 2 dead
		replay.frames.append(PackedFloat32Array([phase, 0.0, 0.0, 0.0]))
	replay.plays = [{"start": 2, "off": 0, "context": "Q1 5:00, 1st & 10"}, {"start": 7, "off": 1, "context": "Q2 4:30, 1st & 10"}]
	var sides := ReplaySides.new()
	for expected in [[0, 0, 0], [3, 0, 0], [4, 0, 0], [5, 1, 0], [6, 1, 0], [7, 1, 0], [10, -1, -1], [1, 0, 0]]:
		replay.time = float(expected[0])
		sides.update(replay)
		assert_eq([sides.offense, sides.field_end], expected.slice(1), "frame %d" % expected[0])
