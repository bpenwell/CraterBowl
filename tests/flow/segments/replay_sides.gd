extends "res://tests/flow/segment.gd"
## #625: real replay keys restore the recorded offense's build and field colors after a turnover.

var qb_id := -1
var offense_build := Vector3.ZERO
var defense_build := Vector3.ZERO

func setup() -> void:
	main.configure(7)
	main.ai.offense_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 19.0)
	main.series.clock.quarter = 2
	main.series.downs.down = 4
	qb_id = main.world.find_role(0, main.Athlete.Role.QB).id
	main.set_controlled(qb_id)

func steps() -> Array:
	return [
		[3, func(): flow._key(KEY_SPACE)],
		[32, _end_down],
		[35, func(): flow._key(KEY_ENTER)],
		[40, _open],
		[44, _check_replay],
		[46, func(): flow._key(KEY_V)],
		[51, _check_live],
	]

func _end_down() -> void:
	offense_build = main.views[qb_id].scale
	main.world.carrier().position.x = -0.5

func _open() -> void:
	check(main.world.offense_team == 1 and _paint() == "HELIOS", "a new drive switches teams and end-zone paint")
	defense_build = main.views[qb_id].scale
	check(defense_build != offense_build, "the former QB uses his defensive build")
	flow._key(KEY_V)
	flow._key(KEY_SPACE)

func _check_replay() -> void:
	check(main.replay_active and main.replay.paused and main.world.offense_team == 1, "V and Space pause the earlier play")
	check(_paint() == "NEBULA" and main.views[qb_id].scale == offense_build, "the replay shows the earlier offense and paint")

func _check_live() -> void:
	check(not main.replay_active and _paint() == "HELIOS" and main.views[qb_id].scale == defense_build,
		"V restores the new drive's paint and defensive build")

func _paint() -> String:
	return main.field_root.get_node("EndZoneName0").text
