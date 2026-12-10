extends RefCounted
## #756: the same 7v7 Deep Shot at LOS 17 against Cover 1 in the flow and visual tests.

const Tick := preload("res://src/sim/tick.gd")

static func lineup(game) -> void:
	game.configure(7)
	game.series.huddles = false
	game.series.start(0, 12.0 + 8.0 * 36.0 / 59.0)
	game.series.downs.down = 3
	game.set_controlled(game.my_id)
	game.world.call_play("Deep Shot")
	game.world.call_defense("cover_1")

static func pass_outcome(game) -> Dictionary:
	var world = game.world
	var outcome := {}
	var on_pass := func(kind, data):
		if kind in ["catch", "interception", "incomplete"]:
			outcome.kind = kind
			outcome.at = data.at
	world.event.connect(on_pass)
	for tick in Tick.HZ * 6:
		world.step(game.ai.think(world, []), Tick.DT)
		if not outcome.is_empty() or world.phase == world.Phase.DEAD:
			break
	world.event.disconnect(on_pass)
	return outcome
