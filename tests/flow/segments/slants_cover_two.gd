extends "res://tests/flow/segment.gd"
## #754: snap 5v5 Slants with Space and let the bot find the Cover 2 crossing window.

const Fixture := preload("res://tests/flow/slants_cover_two_fixture.gd")

func setup() -> void:
	Fixture.lineup(main)

func steps() -> Array:
	return [[4, _snap_and_pass]]

func _snap_and_pass() -> void:
	flow._key(KEY_SPACE)
	check(main.world.phase == main.World.Phase.LIVE, "Space snaps 5v5 Slants")
	var result := Fixture.first_possession(main)
	check(result.get("kind") == "catch" and result.athlete.team == main.world.offense_team,
		"the 5v5 Slants pass reaches its receiver against Cover 2")
