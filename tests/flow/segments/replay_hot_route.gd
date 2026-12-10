extends "res://tests/flow/segment.gd"
## #729: replay entry hides the live hot-route suggestion until the next drive resumes.

func setup() -> void:
	main.configure(5)
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 35.0)
	main.set_controlled(main.my_id)

func steps() -> Array:
	return [
		[3, func(): flow._key(KEY_SPACE)],
		[31, func(): main.world.carrier().position.x = -0.5],
		[35, func(): flow._key(KEY_ENTER)],
		[42, _replay],
		[46, _check_hidden],
		[51, _check_restored],
	]

func _replay() -> void:
	check(main.hot_route.pill.visible, "the next pre-snap down shows the QB's hot-route prompt")
	flow._key(KEY_V)
	flow._key(KEY_SPACE)

func _check_hidden() -> void:
	check(main.replay_active and main.replay.paused and not main.hot_route.pill.visible,
		"the paused replay hides the live hot-route prompt")
	flow._key(KEY_V)

func _check_restored() -> void:
	check(not main.replay_active and main.hot_route.pill.visible,
		"leaving the replay restores the live hot-route prompt")
