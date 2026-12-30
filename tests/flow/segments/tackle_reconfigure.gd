extends "res://tests/flow/segment.gd"
## #918: a reconfigure (rematch, new match, practice) on the very frame of a tackle or a strip.
## The hit starts the carrier's fall (presentation._tackle_fall) and his first ReplayFall, whose
## add_child queues a skeleton update; configure() then detaches his view. That update still runs
## before the view is freed, and with the fall's hug on, athlete_pose and hand_floor read the
## detached skeleton's global transform: three `!is_inside_tree()` engine errors, which smoke's
## engine_errors grep on this run's log fails on. Here: the detached view's fall is stopped, on
## the hit's frame and later in the fall (ragdoll running, getting up), with no error either.

var old_view = null

func setup() -> void:
	_fresh()

func _fresh() -> void:
	main.configure(7)   # a new AI too: turn the bots off again
	main.ai.defense_enabled = false
	main.ai.offense_enabled = false
	main.series.start(0, 30.0)
	main.set_controlled(main.my_id)

func steps() -> Array:
	return [
		[2, _snap.bind("tackle")],
		[40, func(): _hit("tackle"); _reconfigure("on the tackle's frame")],
		[42, _after],
		[44, _snap.bind("fumble")],
		[82, func(): _hit("fumble"); _reconfigure("on the fumble's frame")],
		[84, _after],
		[86, _snap.bind("ragdoll")],
		[124, _hit.bind("tackle")],
		[144, func():
			check(old_view.fall._sim != null, "his ragdoll is down")
			_reconfigure("with the ragdoll down")],
		[146, _after],
		[148, _snap.bind("get-up")],
		[186, _hit.bind("tackle")],
		[261, func():
			check(old_view.fall.rising(), "he is getting up")
			_reconfigure("while he gets up")],
		[263, _after],
	]

func _snap(what: String) -> void:
	check(main.world.snap(), "the down snaps (%s)" % what)

func _hit(kind: String) -> void:
	var w = main.world
	var qb = w.carrier()
	check(qb != null and w.phase == main.World.Phase.LIVE, "the QB has the snap")
	if qb == null:
		return
	var lb = w.find_role(1, main.Athlete.Role.LB)
	if kind == "fumble":
		w._fumble(qb, lb)   # a strip (Tackling.fumble), without the dice
	else:
		w._whistle("tackle", {"by": lb.id, "carrier": qb.id, "team": qb.team})
	old_view = main.views[qb.id]
	check(old_view.is_falling(), "the %s starts his fall" % kind)

func _reconfigure(when: String) -> void:
	main.configure(7)
	check(not old_view.is_inside_tree() and not old_view.is_falling() and not old_view.pose.secure_turf,
		"configure %s stops the fall on his detached view" % when)

func _after() -> void:
	check(not is_instance_valid(old_view), "his old view is freed")
	check(main.views.all(func(v): return v.is_inside_tree() and not v.is_falling()), "the new match stands")
	_fresh()
