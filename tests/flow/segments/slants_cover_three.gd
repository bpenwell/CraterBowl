extends "res://tests/flow/segment.gd"
## #755: snap 7v7 Slants against Cover 3, then let the bot run its throwing-lane read.

const Fixture := preload("res://tests/flow/bot_pass_fixture.gd")

func setup() -> void:
	Fixture.slants_cover_three_lineup(main)

func steps() -> Array:
	return [[4, _snap_and_pass]]

func _snap_and_pass() -> void:
	flow._key(KEY_SPACE)
	check(main.world.phase == main.World.Phase.LIVE, "Space snaps 7v7 Slants")
	var result := Fixture.first_possession(main)
	check(result.get("kind") == "catch" and result.athlete.team == main.world.offense_team,
		"the 7v7 Slants pass reaches its receiver against Cover 3")
