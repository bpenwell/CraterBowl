extends "res://tests/test_case.gd"
## #611: the turf correction follows the actual football mesh as the ball rolls.

const Football := preload("res://src/game/art/football.gd")

func test_turf_lift_clears_the_rendered_mesh_at_each_angle() -> void:
	var vertices: PackedVector3Array = Football.mesh().surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for angles in [Vector3.ZERO, Vector3(PI * 0.5, 0, 0), Vector3(0.67, 0.12, 0.84), Vector3(-1.0, 0.4, 0.2)]:
		var ball := Transform3D(Basis.from_euler(angles), Vector3(0, 0.1, 0))
		var lowest := INF
		for vertex in vertices:
			lowest = minf(lowest, (ball * vertex).y)
		assert_near(Football.turf_lift(ball), -lowest, 0.00001, "minimum lift at orientation %s" % angles)

func test_turf_lift_leaves_a_clear_ball_in_place() -> void:
	var ball := Transform3D(Basis.IDENTITY, Vector3(0, 0.17, 0))
	assert_eq(Football.turf_lift(ball), 0.0, "sideways at a height below the half-length")
	ball = Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0, 1, 0))
	assert_eq(Football.turf_lift(ball), 0.0, "upright in the air")
