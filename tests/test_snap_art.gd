extends "res://tests/test_case.gd"
## #470: the view takes off at the hand, continuously rejoins the sim path and
## blends the arms up and back without changing the sim's snap clock.

const SnapArt := preload("res://src/game/art/snap_art.gd")

func test_the_drawn_flight_joins_the_existing_snap_path() -> void:
	var spot := Vector3(14.0, 1.1, -40.0)
	var qb := Vector3(14.0, 1.1, -37.0)
	var offset := Vector3(-0.12, -0.9, -0.2)
	assert_eq(SnapArt.flight_point(spot, offset, 0.0), spot + offset)
	assert_eq(SnapArt.flight_point(qb, offset, 1.0), qb)
	var last := spot + offset
	for i in range(1, 22):
		var progress := i / 21.0
		var at := SnapArt.flight_point(spot.lerp(qb, progress), offset, progress)
		assert_true(at.y >= last.y and at.z > last.z and at.distance_to(last) < 0.25,
			"the flight rises and moves to the QB without a jump at tick %d" % i)
		last = at

func test_hike_blends_out_over_the_snap() -> void:
	assert_eq(SnapArt.hike_weight(0.0), 0.0)
	assert_true(SnapArt.hike_weight(0.1) < SnapArt.hike_weight(0.2))
	assert_near(SnapArt.hike_weight(SnapArt.FOLLOW_THROUGH), 1.0)
	assert_true(SnapArt.hike_weight(0.4) > SnapArt.hike_weight(0.8))
	assert_eq(SnapArt.hike_weight(1.0), 0.0)
