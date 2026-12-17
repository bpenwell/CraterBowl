extends "res://tests/flow/segment.gd"
## #788: at FINAL nothing pre-snap is drawn (hot-route prompt, route art) and H picks nobody,
## even if the world still says pre-snap.

func setup() -> void:
	main.configure(5)
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 35.0)
	main.set_controlled(main.my_id)

func steps() -> Array:
	return [
		[10, _end_match],
		[15, _check_clear],
		[20, _check_key_ignored],
	]

func _end_match() -> void:
	check(main.hot_route.pill.visible and main.route_mesh.get_surface_count() > 0,
		"before FINAL the prompt and route art are up")
	main.series.clock.final = true

func _check_clear() -> void:
	check(main.world.phase == main.world.Phase.PRESNAP, "the world still says pre-snap")
	check(not main.hot_route.pill.visible, "FINAL: no hot-route prompt")
	check(main.route_mesh.get_surface_count() == 0, "FINAL: no route art")
	flow._key(KEY_H)

func _check_key_ignored() -> void:
	check(main.hot_route.target_id == -1, "FINAL: H picks no receiver")
