extends "res://tests/flow/segment.gd"
## #470: start a snap through Space and check the visible flight and follow-through
## without changing when the quarterback takes possession. 3v3 has no center.

var _center
var _qb: int
var _palm: Vector3

func setup() -> void:
	super.setup()
	main.ai.defense_enabled = false
	main.series.huddles = false
	main.series.start(0, 40.0)
	main.set_controlled(main.my_id)
	_center = main.views[main.world.find_role(0, main.Athlete.Role.C).id]
	_qb = main.world.find_role(0, main.Athlete.Role.QB).id

func steps() -> Array:
	return [[24, _snap], [25, _release], [31, _follow_through], [48, _received], [53, _centerless]]

func _snap() -> void:
	_palm = _center.ball_transform().origin
	flow._key(KEY_SPACE)
	check(main.world.snap_in_flight(), "Space starts the center-to-QB snap")

func _release() -> void:
	var flight: Vector3 = main.ball_view.global_position
	var gap: float = flight.distance_to(_palm)
	check(gap < 0.4, "the drawn flight begins at the last center palm (%.2f yd)" % gap)

func _follow_through() -> void:
	check(_center.pose.hike_weight > 0.5 and not main.world.ball.is_held_by(_qb), "center follows through while the snap is in flight")

func _received() -> void:
	check(_center.pose.hike_weight == 0.0 and main.world.ball.is_held_by(_qb), "center returns to his normal pose as the QB takes the snap")

func _centerless() -> void:
	main.configure(3)
	main.series.huddles = false
	main.series.start(0, 40.0)
	main.set_controlled(main.my_id)
	flow._key(KEY_SPACE)
	check(main.world.phase == main.World.Phase.LIVE and main.world.ball.is_held_by(main.my_id), "3v3 Space still gives the QB instant possession")
