extends "res://tests/flow/segment.gd"
## #843: snap through the normal key while a disconnected receiver's seat is reserved.
## The bot runs the receiver's route during the reconnect window.

var receiver
var start: Vector2

func setup() -> void:
	main.configure(3)
	main.series.huddles = false
	main.series.start(0, 30.0)
	main.ai.defense_enabled = false
	receiver = main.world.athlete_at_slot(0, 1)
	main.roster.claim(42, main.roster.slot_of_athlete(receiver.id))
	check(main.roster.reserve(42, receiver.id), "the receiver's seat is held for reconnect")

func steps() -> Array:
	return [
		[1, func():
			check(main.world.call_play("Slants"), "the offense calls Slants")
			start = receiver.position
			flow._key(KEY_SPACE)
			check(main.world.phase == main.World.Phase.LIVE, "Space snaps with a reserved receiver")],
		[30, func():
			check(receiver.position.distance_to(start) > 1.0, "the bot runs the reserved receiver's route")],
	]
