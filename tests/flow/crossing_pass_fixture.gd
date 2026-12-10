extends RefCounted
## #614, #761: 3v3 crossing throws against Cover 2 and Cover 1.

const Tick := preload("res://src/sim/tick.gd")
const PLAYS := ["Mesh", "Slants"]

static func lineup(game, play: String, coverage := "cover_2") -> void:
	game.configure(3)
	game.series.huddles = false
	var down := 1 if play == "Mesh" else 2
	# On the Cover 1 Slants spot, the original read is intercepted.
	var spot_index := 22 if coverage == "cover_1" and play == "Slants" else down + 2
	game.series.start(0, 12.0 + spot_index * 36.0 / 59.0)
	game.series.downs.down = down
	game.set_controlled(game.my_id)
	game.world.call_play(play)
	game.world.call_defense(coverage)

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
