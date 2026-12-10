extends "res://tests/flow/segment.gd"
## #615: on a real 3v3 snap, the bot reads away from the underneath linebacker.
const Tick := preload("res://src/sim/tick.gd")

func setup() -> void:
	main.configure(3)
	main.series.huddles = false
	main.series.start(0, 15.6)
	main.set_controlled(main.my_id)
	main.world.call_play("Deep Shot")

func steps() -> Array:
	return [[4, _pass]]

func _pass() -> void:
	var w = main.world
	var received := []
	var read := func(name, data):
		if name in ["catch", "interception"]:
			received.append(w.get_athlete(data.by))
	w.event.connect(read)
	flow._key(KEY_SPACE)
	check(w.phase == main.World.Phase.LIVE, "Space starts 3v3 Deep Shot")
	for i in 360:
		w.step(main.ai.think(w, []), Tick.DT)
		if not received.is_empty() or w.phase == main.World.Phase.DEAD:
			break
	w.event.disconnect(read)
	check(not received.is_empty() and received[0].team == w.offense_team and received[0].position.x > w.field.width * 0.65,
		"the bot throws over the outside lane to its receiver")
