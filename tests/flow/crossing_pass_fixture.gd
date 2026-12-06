extends RefCounted
## #614: two crossing throws that Cover 2 picked off at the old read time.

const Tick := preload("res://src/sim/tick.gd")
const PLAYS := ["Mesh", "Slants"]

static func lineup(game, play: String) -> void:
	game.configure(3)
	game.series.huddles = false
	var down := 1 if play == "Mesh" else 2
	game.series.start(0, 12.0 + (down + 2) * 36.0 / 59.0)
	game.series.downs.down = down
	game.set_controlled(game.my_id)
	game.world.call_play(play)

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
