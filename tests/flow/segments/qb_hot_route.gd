extends "res://tests/flow/segment.gd"
## #347: the QB presses H to pick a receiver and F to hot-route them through the real key
## handler; the route, the HOT tag, the pill and the route art follow, moving it restores
## the first receiver, and the next down starts clean: no hot route and no H pick (#743).

var art_key := 0
var left_id := -1

func setup() -> void:
	main.opening_kickoff = false
	main.configure(5)
	main.auto_next = false
	main.pov_enabled = false
	main.series.start(0, 30.0)
	main.set_controlled(main.my_id)

func steps() -> Array:
	return [
		[4, func():
			var w = main.world
			check(w.get_athlete(main.my_id).role == main.Athlete.Role.QB, "you are the offense's QB")
			main.do_action({"a": "play", "p": "Mesh"})
			left_id = w.receivers_in_order()[0].id
			art_key = main.route_art._route_key
			flow._key(KEY_F)
			check(w.hot_route_id == -1, "F does nothing until H picks a receiver")
			flow._key(KEY_H)
			check(main.hot_route.target_id == left_id, "H points at the left WR first")
			flow._key(KEY_F)],
		[8, func():
			var w = main.world
			check(w.hot_route_id == left_id and w.route_of[left_id] == "CURL", "F hot-routes the left WR from IN to CURL")
			check(main.hot_route.pill.visible and main.hot_route.label.text.begins_with("HOT L WR: CURL"), "the pill names the hot route: %s" % main.hot_route.label.text)
			check(main.route_art._route_key != art_key, "route art redraws for the hot route")
			flow._key(KEY_H)
			flow._key(KEY_H)
			flow._key(KEY_F)],
		[12, func():
			var w = main.world
			var rb = w.find_role(0, main.Athlete.Role.RB)
			check(w.hot_route_id == rb.id and w.route_of[rb.id] == "POST", "H H F moves the hot route to the RB (CURL to POST)")
			check(w.route_of[left_id] == "IN", "the left WR is back on the called IN")
			flow._key(KEY_SPACE)
			check(w.phase == w.Phase.LIVE, "Space snaps the hot-routed play")],
		[30, func():
			check(not main.hot_route.pill.visible, "the pill hides once live")
			check(main.hot_route.target_id == -1, "the snap drops the H pick (#743): it was on the RB")
			flow._force_dead_if_live()
			flow._key(KEY_ENTER)
			check(main.world.hot_route_id == -1, "the next down starts with no hot route")],
		[34, func():
			var w = main.world
			check(w.phase == w.Phase.PRESNAP and main.hot_route.active(), "the next down is pre-snap and you can hot-route")
			check(main.hot_route.target_id == -1, "the next down starts with nobody picked (#743)")
			check(main.hot_route.label.text.begins_with("HOT ROUTE:"), "the pill asks for a pick: %s" % main.hot_route.label.text)
			flow._key(KEY_H)
			check(main.hot_route.target_id == w.receivers_in_order()[0].id, "H starts the cycle at the left WR again")
			main.configure(5)   # a new match in mid pre-snap: the same ids exist, but the pick is the old match's
			check(main.hot_route.target_id == -1, "a new match starts with nobody picked (#743)")],
	]
