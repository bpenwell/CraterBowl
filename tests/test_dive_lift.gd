extends "res://tests/test_case.gd"
## #587: preserve the clearance floor and ease downward with the display delta.

const PlayerNode := preload("res://src/game/player.gd")
const Tick := preload("res://src/sim/tick.gd")

func test_prone_lift_rises_immediately_and_settles_smoothly() -> void:
	assert_near(PlayerNode.settle_prone_lift(0.27, 0.56, Tick.DT), 0.56, 0.001, "hands and head clear the turf")
	var next := PlayerNode.settle_prone_lift(0.56, 0.27, Tick.DT)
	assert_true(next < 0.56 and next > 0.48, "the body eases down after the cross-fade")
	var half := PlayerNode.settle_prone_lift(0.56, 0.27, Tick.DT / 2.0)
	assert_near(PlayerNode.settle_prone_lift(half, 0.27, Tick.DT / 2.0), next, 0.001, "display rate does not change the easing")
	for frame in 60:
		next = PlayerNode.settle_prone_lift(next, 0.27, Tick.DT)
	assert_near(next, 0.27, 0.001, "the body settles at the new clearance floor")
