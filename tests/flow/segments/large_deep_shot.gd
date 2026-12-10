extends "res://tests/flow/segment.gd"
## #613: snap a 5v5 Deep Shot with Space and let the bot run its read.

const Fixture := preload("res://tests/flow/bot_pass_fixture.gd")

func setup() -> void:
	Fixture.deep_shot_lineup(main)

func steps() -> Array:
	return [[4, _pass]]

func _pass() -> void:
	flow._key(KEY_SPACE)
	check(main.world.phase == main.World.Phase.LIVE, "Space snaps 5v5 Deep Shot")
	var result := Fixture.first_possession(main)
	check(result.get("kind") == "catch" and result.athlete.team == main.world.offense_team,
		"the bot's Deep Shot read delivers the ball to his receiver")
