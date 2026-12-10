extends RefCounted
## #754: same second-down Slants snap for the game flow and the visual comparison.

const Tick := preload("res://src/sim/tick.gd")

static func lineup(game) -> void:
	game.configure(5)
	game.series.huddles = false
	# Spot 22 of the 60-spot sample: the previous read throws an interception.
	game.series.start(0, 12.0 + 22 * 36.0 / 59.0)
	game.series.downs.down = 2
	game.world.call_play("Slants")
	game.set_controlled(game.my_id)

static func first_possession(game) -> Dictionary:
	var world = game.world
	var result := {}
	var on_event := func(kind, data):
		if kind in ["catch", "interception"]:
			result.kind = kind
			result.athlete = world.get_athlete(data.by)
	world.event.connect(on_event)
	# The key handler owns the snap. Give the QB and every off-ball athlete to the
	# real bot AI after the snap so even the controlled QB follows the bot read.
	for tick in Tick.HZ * 6:
		world.step(game.ai.think(world, []), Tick.DT)
		if not result.is_empty() or world.phase == world.Phase.DEAD:
			break
	world.event.disconnect(on_event)
	return result
