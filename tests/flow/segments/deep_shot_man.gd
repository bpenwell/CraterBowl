extends "res://tests/flow/segment.gd"
## #756: the bot completes the same 7v7 Deep Shot after Space snaps against Cover 1.

const Fixture := preload("res://tests/flow/deep_shot_man_fixture.gd")

func setup() -> void:
	Fixture.lineup(main)

func steps() -> Array:
	return [[4, _snap_and_pass]]

func _snap_and_pass() -> void:
	flow._key(KEY_SPACE)
	check(main.world.phase == main.World.Phase.LIVE, "Space snaps 7v7 Deep Shot")
	var outcome := Fixture.pass_outcome(main)
	check(outcome.get("kind") == "catch" and outcome.at.y >= main.world.los_y + 10.0,
		"Deep Shot finds a receiver at least ten yards downfield against Cover 1")
