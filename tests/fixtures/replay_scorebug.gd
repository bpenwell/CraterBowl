extends RefCounted
## Scripted match states run through the game's normal recorder for the scorebug regressions.

const SIZE := 3
const FIELD_LENGTH: float = preload("res://src/sim/match_config.gd").SIZES[SIZE]["length"]

static func record(game) -> int:
	game.configure(SIZE)
	game.opening_kickoff = false
	game.auto_next = false
	game.auto_replay = false
	game.pov_enabled = false
	game.ai.offense_enabled = false
	game.ai.defense_enabled = false
	set_situation(game, 0, 20.0, 26.0, 2, [3, 7])
	game.replay.record_event("snap", {})
	for i in game.Replay.FRAME_EVERY:
		game.replay_motion.record()
	var change: int = game.replay.frames.size()
	set_situation(game, 1, 28.0, 38.0, 1, [3, 13])
	for i in game.Replay.FRAME_EVERY:
		game.replay_motion.record()
	game.replay.record_event("out_of_bounds", {"spot": Vector2(10.0, 28.0), "team": 1})
	set_situation(game, 0, 43.0, 47.0, 3, [10, 13])
	game.series.clock.quarter = 4
	game.series.clock.remaining = 125.0
	return change

static func set_situation(game, offense: int, los: float, line_to_gain: float, down: int, score: Array) -> void:
	game.series.start(offense, los)
	game.series.downs.down = down
	game.series.downs.first_down_y = line_to_gain
	game.series.score = score
	game.series._setup_formation()
