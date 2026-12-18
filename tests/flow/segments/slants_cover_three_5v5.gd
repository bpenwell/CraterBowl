extends "res://tests/flow/segment.gd"
## #767: 5v5 Slants finds a crossing wide receiver against Cover 3 after a Space snap.

const Fixture := preload("res://tests/flow/slants_cover_two_fixture.gd")

func setup() -> void:
	Fixture.lineup(main)
	main.world.call_defense("cover_3")

func steps() -> Array:
	return [[4, _snap_and_pass]]

func _snap_and_pass() -> void:
	flow._key(KEY_SPACE)
	check(main.world.phase == main.World.Phase.LIVE, "Space snaps 5v5 Slants against Cover 3")
	var result := Fixture.first_possession(main)
	check(result.get("kind") == "catch" and result.athlete.team == main.world.offense_team
		and result.athlete.role == main.Athlete.Role.WR, "a crossing wide receiver catches the 5v5 Cover 3 pass")
