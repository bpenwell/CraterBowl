extends "res://tests/test_case.gd"
## #487: the lying carrier receives the same wrist clearance as the get-up clip.

const HandFloor := preload("res://src/game/art/hand_floor.gd")

func test_clearance_runs_for_the_held_ball_fall_or_the_get_up() -> void:
	assert_true(HandFloor.needs_clearance("Idle", true), "the ragdoll carrier gets wrist clearance before rising")
	assert_true(HandFloor.needs_clearance("u2/LayToIdle", false), "the get-up clears the wrists with or without the ball")
	assert_true(not HandFloor.needs_clearance("Idle", false), "ordinary idle leaves the arms on the clip")
