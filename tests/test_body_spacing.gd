extends "res://tests/test_case.gd"
## #458: drawn bodies keep a body apart (src/game/components/body_spacing.gd). The pure spread
## step: a crowd settles to a body apart, a body on the turf and a standing one pass through
## each other (a runner steps over a man who is down, as in the sim), SKIP views stay put. The
## component in the real scene: tests/visual/body_spacing_test.gd.

const BodySpacing := preload("res://src/game/components/body_spacing.gd")
const World := preload("res://src/sim/world.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const T := preload("res://src/sim/tuning.gd")
const K := BodySpacing.Kind
const GAP := T.BODY_RADIUS * 2.0 - 0.05   # a crowd settles within a few cm of a body apart

func _closest(pts: PackedVector2Array) -> float:
	var out := INF
	for i in pts.size():
		for j in range(i + 1, pts.size()):
			out = minf(out, pts[i].distance_to(pts[j]))
	return out

func _kinds(n: int, kind: int) -> PackedByteArray:
	var out := PackedByteArray()
	for i in n:
		out.append(kind)
	return out

func test_scrum_spreads_a_body_apart() -> void:
	# The sim's own scrum: eight players driving in on one spot overlap there (one push a tick).
	var w := World.new()
	w.add_athlete(0, Athlete.Role.C, Vector2(26, 20))
	w.add_athlete(0, Athlete.Role.QB, Vector2(26, 15))
	var spot := Vector2(12, 34)
	for k in 8:
		w.add_athlete(k % 2, Athlete.Role.LB if k % 2 else Athlete.Role.WR, spot + Vector2.from_angle(TAU * k / 8.0) * 3.0)
	w.setup_formation(25.0)
	for k in 8:
		w.athletes[2 + k].position = spot + Vector2.from_angle(TAU * k / 8.0) * 3.0
	w.snap()
	for t in 45:
		var inputs := {}
		for k in 8:
			var a: Athlete = w.athletes[2 + k]
			inputs[a.id] = {"dir": (spot - a.position).normalized(), "sprint": true}
		w.step(inputs, 1.0 / 60.0)
	var pts := PackedVector2Array()
	for k in 8:
		pts.append(w.athletes[2 + k].position)
	var sim := _closest(pts)
	var drawn := _closest(BodySpacing.spread(pts, _kinds(8, K.STANDING)))
	assert_true(drawn >= GAP, "drawn scrum %.3f yd apart (sim %.3f)" % [drawn, sim])

func test_stacked_bodies_spread() -> void:
	var pts := PackedVector2Array([Vector2(5, 5), Vector2(5.01, 5), Vector2(5, 5.02), Vector2(4.99, 4.99)])
	assert_true(_closest(BodySpacing.spread(pts, _kinds(4, K.STANDING))) >= GAP, "four on one spot spread")
	pts = PackedVector2Array([Vector2(5, 5), Vector2(5.2, 5)])
	assert_true(_closest(BodySpacing.spread(pts, _kinds(2, K.ON_TURF))) >= GAP, "two down on one spot lie apart")

func test_standing_and_down_pass_through() -> void:
	var pts := PackedVector2Array([Vector2(5, 5), Vector2(5.2, 5)])
	var out := BodySpacing.spread(pts, PackedByteArray([K.STANDING, K.ON_TURF]))
	assert_eq(out[0], Vector2(5, 5), "the runner stays over the body on the turf")
	assert_eq(out[1], Vector2(5.2, 5), "the body on the turf stays")

func test_skip_views_stay_put() -> void:
	var pts := PackedVector2Array([Vector2(5, 5), Vector2(5.2, 5), Vector2(5.1, 5.1)])
	var out := BodySpacing.spread(pts, PackedByteArray([K.SKIP, K.STANDING, K.SKIP]))
	assert_eq(out[0], Vector2(5, 5), "a falling body owns his spot")
	assert_eq(out[1], Vector2(5.2, 5), "and pushes nobody")
