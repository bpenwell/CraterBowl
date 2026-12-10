extends RefCounted
## Shared lineup and first-possession driver for the bot throwing scenarios.

const Tick := preload("res://src/sim/tick.gd")

static func deep_shot_lineup(game) -> void:
	_lineup(game, 5, 2, 3, "Deep Shot", "cover_2")

static func slants_cover_three_lineup(game) -> void:
	_lineup(game, 7, 19, 2, "Slants", "cover_3")

static func _lineup(game, size: int, spot_index: int, down: int, play: String, coverage: String) -> void:
	game.configure(size)
	game.series.huddles = false
	game.series.start(0, 12.0 + spot_index * 36.0 / 59.0)
	game.series.downs.down = down
	game.set_controlled(game.my_id)
	game.world.call_play(play)
	game.world.call_defense(coverage)

## Run the real bot decision after the caller has snapped with Space.
static func first_possession(game) -> Dictionary:
	var w = game.world
	var result := {}
	var read := func(kind, data):
		if kind in ["catch", "interception"]:
			result.athlete = w.get_athlete(data.by)
			result.kind = kind
	w.event.connect(read)
	for tick in Tick.HZ * 6:
		w.step(game.ai.think(w, []), Tick.DT)
		if not result.is_empty() or w.phase == w.Phase.DEAD:
			break
	w.event.disconnect(read)
	return result
