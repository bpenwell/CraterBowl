extends RefCounted
## #613: one of the larger Classic Deep Shots that went to an underneath defender.

const Tick := preload("res://src/sim/tick.gd")
const SPOT := 12.0 + 2.0 * 36.0 / 59.0

static func lineup(game) -> void:
	game.configure(5)
	game.series.huddles = false
	game.series.start(0, SPOT)
	game.series.downs.down = 3
	game.set_controlled(game.my_id)
	game.world.call_play("Deep Shot")

## Run the real bot decision after the caller has snapped with Space.
static func first_possession(game) -> Dictionary:
	var w = game.world
	var result := {}
	var read := func(kind, data):
		if kind in ["catch", "interception"]:
			result.athlete = w.get_athlete(data.by)
			result.kind = kind
	w.event.connect(read)
	for tick in 360:
		w.step(game.ai.think(w, []), Tick.DT)
		if not result.is_empty() or w.phase == w.Phase.DEAD:
			break
	w.event.disconnect(read)
	return result
