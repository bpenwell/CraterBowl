extends "res://tests/flow/segment.gd"
## #873: real snap and next-play keys drive the recent-result lifecycle.

const Tick := preload("res://src/sim/tick.gd")

func setup() -> void:
	main.opening_kickoff = false
	main.configure(3)
	main.auto_next = false
	main.series.huddles = false
	main.series.start(0, 25.0)
	main.set_controlled(main.my_id)
	main.play_picker_open = false

func steps() -> Array:
	return [[2, _run_out], [6, _verify_and_advance], [10, _verify_next_snap]]

func _run_out() -> void:
	flow._key(KEY_SPACE)
	var carrier = main.world.carrier()
	check(carrier != null and carrier.id == main.my_id, "Space snaps the ball to the QB")
	if carrier == null:
		return
	carrier.position = Vector2(-0.2, 37.0)
	main.world.step({}, Tick.DT)
	check(main.world.phase == main.World.Phase.DEAD, "the real sideline ruling ends the run")

func _verify_and_advance() -> void:
	var label := main.find_child("LastPlayResult", true, false) as Label
	check(label != null and label.visible and label.text == "Run by %s for 12 yd, out of bounds" % main.owner_name(main.my_id),
		"the completed run shows the carrier, gain, and ruling")
	flow._key(KEY_ENTER)

func _verify_next_snap() -> void:
	flow._key(KEY_SPACE)
	var label := main.find_child("LastPlayResult", true, false) as Label
	check(main.world.phase == main.World.Phase.LIVE and label != null and label.text.is_empty(),
		"the next snap clears the previous play result")
