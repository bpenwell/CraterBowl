extends "res://tests/test_case.gd"
## #33 right-stick aim: the stick-to-aim math in src/game/components/stick_aim.gd (deadzone,
## easing, rest = exactly zero). The input routing (Launch -> Controls.right_stick(), POV look,
## follow-camera orbit + aim range, a pad-only completed pass) is driven end to end
## in tests/flow/segments/right_stick_aim.gd; the arc it moves is captured by
## tests/visual/stick_aim_test.gd.

const StickAim := preload("res://src/game/components/stick_aim.gd")

func test_deadzone_and_rim() -> void:
	assert_eq(StickAim.shape(Vector2.ZERO), Vector2.ZERO, "rest")
	assert_eq(StickAim.shape(Vector2(0.15, -0.1)), Vector2.ZERO, "drift inside the deadzone is nothing")
	assert_near(StickAim.shape(Vector2(StickAim.DEADZONE + 0.001, 0)).length(), 0.0, 0.002, "just past the deadzone starts from 0")
	assert_near(StickAim.shape(Vector2(1, 0)).x, 1.0, 0.0001, "full tilt right")
	assert_near(StickAim.shape(Vector2(0, -1)).y, -1.0, 0.0001, "full tilt up")
	assert_near(StickAim.shape(Vector2(0.9, 0.9)).length(), 1.0, 0.0001, "a corner past the rim is clamped to 1")
	var half := StickAim.shape(Vector2(0.6, 0))
	assert_near(half.x, 0.5, 0.0001, "rescaled from the deadzone edge: 0.6 -> 0.5")
	var diag := StickAim.shape(Vector2(0.5, -0.5))
	assert_near(diag.angle(), Vector2(1, -1).angle(), 0.0001, "direction kept")

func test_step_eases_toward_the_stick_and_rests_at_exact_zero() -> void:
	var s := StickAim.new()
	var dt := Tick.DT
	var first := s.step(Vector2(1, 0), dt)
	assert_true(first.x > 0.0 and first.x < dt, "first frame moves a little, not full tilt (%.4f)" % first.x)
	assert_near(s.tilt.x, 1.0 - exp(-StickAim.RATE * dt), 0.0001, "1 - exp(-k*dt) easing")
	for i in 30:
		s.step(Vector2(1, 0), dt)
	assert_true(s.tilt.x > 0.99, "half a second of full tilt reaches it (%.3f)" % s.tilt.x)
	assert_near(s.step(Vector2(1, 0), dt).x, s.tilt.x * dt, 0.000001, "returns tilt x delta")
	var frames := 0
	while s.step(Vector2.ZERO, dt) != Vector2.ZERO:
		frames += 1
		assert_true(frames < 60, "comes to rest within a second")
		if frames >= 60:
			break
	assert_eq(s.tilt, Vector2.ZERO, "released: tilt snaps to exactly zero (no endless tiny aim work)")
	assert_eq(s.step(Vector2(0.1, 0.1), dt), Vector2.ZERO, "drift at rest does no work")
	s.free()

func test_easing_is_frame_rate_independent() -> void:
	var a := StickAim.new()
	var b := StickAim.new()
	for i in 6:
		a.step(Vector2(0, -1), Tick.DT)
	for i in 15:
		b.step(Vector2(0, -1), 1.0 / 150.0)
	assert_near(a.tilt.y, b.tilt.y, 0.0001, "0.1 s of tilt at 60 and 150 Hz agree")
	a.free()
	b.free()
