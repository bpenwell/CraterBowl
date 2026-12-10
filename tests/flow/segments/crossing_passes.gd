extends "res://tests/flow/segment.gd"
## #614: real Space inputs start 3v3 Mesh and Slants before the bot chooses its throw.

const Fixture := preload("res://tests/flow/crossing_pass_fixture.gd")

func steps() -> Array:
	return [[4, _pass.bind("Mesh")], [8, _pass.bind("Slants")]]

func _pass(play: String) -> void:
	Fixture.lineup(main, play)
	flow._key(KEY_SPACE)
	check(main.world.phase == main.World.Phase.LIVE, "Space snaps 3v3 %s" % play)
	var result := Fixture.first_possession(main)
	check(result.get("kind") == "catch" and result.athlete.team == main.world.offense_team,
		"the offense catches the %s pass against Cover 2" % play)
