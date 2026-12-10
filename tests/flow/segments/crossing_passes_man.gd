extends "res://tests/flow/segment.gd"
## #761: 3v3 Cover 1 permits completions on both crossing calls after real Space snaps.

const Fixture := preload("res://tests/flow/crossing_pass_fixture.gd")

func steps() -> Array:
	return [[4, _pass.bind("Mesh")], [8, _pass.bind("Slants")]]

func _pass(play: String) -> void:
	Fixture.lineup(main, play, "cover_1")
	flow._key(KEY_SPACE)
	check(main.world.phase == main.World.Phase.LIVE, "Space snaps 3v3 %s" % play)
	var result := Fixture.first_possession(main)
	check(result.get("kind") == "catch" and result.athlete.team == main.world.offense_team,
		"the offense catches %s against Cover 1" % play)
