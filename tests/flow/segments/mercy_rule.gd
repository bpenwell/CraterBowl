extends "res://tests/flow/segment.gd"
## #90: the normal next-play input gives a 28-point touchdown its try before FINAL.

func setup() -> void:
	main.configure(5)
	main.series.start(0, 45.0)
	main.series.mercy_enabled = true
	main.series.score = [22, 0]
	main.series.last_result = {"type": "touchdown", "team": 0}
	main.world.phase = main.World.Phase.DEAD

func steps() -> Array:
	return [[4, _start_try], [10, _finish_try], [15, _check_final]]

func _start_try() -> void:
	flow._key(KEY_ENTER)
	check(main.series.score == [28, 0] and main.series.state == main.Match.State.TRY
		and not main.series.is_final(), "a touchdown to 28 keeps the conversion attempt")

func _finish_try() -> void:
	main.world.phase = main.World.Phase.DEAD
	main.series.last_result = {"type": "incomplete"}
	flow._key(KEY_ENTER)
	check(main.series.is_final() and main.series.mercy_ended, "resolving the try ends the match by mercy")

func _check_final() -> void:
	check(main.pres.overlay.clock_l.text == "FINAL" and main.pres.overlay.down_l.text == "MERCY RULE",
		"the scorebug gives the final result and its cause")
