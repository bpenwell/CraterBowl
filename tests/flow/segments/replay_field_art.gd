extends "res://tests/flow/segment.gd"
## #624: V from the next pre-snap uses the recorded line and restores the live field on exit.

const Driver := preload("res://tests/flow/replay_field_driver.gd")

func setup() -> void:
	Driver.setup(main)

func steps() -> Array:
	return [
		[3, _snap],
		[35, func(): Driver.next_presnap(main)],
		[38, _open_replay],
		[41, _check_replay],
		[42, func(): main.replay.last_play().erase("los")],
		[45, func(): check(not main.los_marker.visible, "a legacy recording without a line hides the marker")],
		[46, func(): flow._key(KEY_V)],
		[49, _check_live],
	]

func _snap() -> void:
	flow._key(KEY_SPACE)
	check(main.world.phase == main.World.Phase.LIVE, "Space starts the play to record")

func _open_replay() -> void:
	check(Driver.live_art_visible(main), "the next pre-snap shows live field art")
	flow._key(KEY_V)
	check(main.replay_active, "V opens the previous play from the next pre-snap")
	main.replay.paused = true

func _check_replay() -> void:
	check(main.los_marker.visible and is_equal_approx(-main.los_marker.position.z, Driver.RECORDED_LOS),
		"the replay line is at the recorded spot")
	check(Driver.replay_art_hidden(main), "the live first-down marker, chains, barrier and routes are hidden")

func _check_live() -> void:
	check(not main.replay_active and main.los_marker.visible and is_equal_approx(-main.los_marker.position.z, Driver.LIVE_LOS),
		"V restores the next play's live line")
	check(Driver.live_art_visible(main), "the live first-down marker, chains, barrier and routes return")
