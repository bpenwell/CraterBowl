extends "res://tests/flow/segment.gd"
## #534: Space snaps a level-two blocking rep, and real Grab plus mirror input wins it.

const Driver := preload("res://tests/flow/blocking_station_driver.gd")

func setup() -> void:
	Driver.start(main, 2)

func steps() -> Array:
	var result := [[1, _snap]]
	for frame in range(2, 183):
		result.append([frame, _mirror])
	result.append([183, _check_result])
	return result

func _snap() -> void:
	Driver.hold_grab(true)
	flow._key(KEY_SPACE)
	check(main.world.phase == main.World.Phase.LIVE, "Space snaps the level-two blocking rep")

func _mirror() -> void:
	main.input_override = Driver.grab(main.world, main.drill, true)["dir"]

func _check_result() -> void:
	Driver.hold_grab(false)
	main.input_override = null
	check(main.drill.coach.rep_mirrors > 0, "the live Grab input mirrored the rusher")
	check(main.drill.successes == 4 and main.drill.last_result == "CLEAN POCKET",
		"mirroring the rusher keeps a clean pocket at level two (%s)" % main.drill.last_result)
