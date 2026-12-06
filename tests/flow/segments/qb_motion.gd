extends "res://tests/flow/segment.gd"
## #348: the QB sends a receiver in motion through the real key handler. Once the offense is set
## the status pill names the motion key; H picks the right WR and Z sends him across (no snap),
## the rest stay set, the pill and the route art follow him, a second Z adds no second man, Space
## snaps with him moving and his route starts from there, and the next down starts clean.

var wr_id := -1
var start := Vector2.ZERO
var art_key := 0
var set_at := {}     # everyone else's spot when he started
var sent := false

func setup() -> void:
	main.opening_kickoff = false
	main.configure(5)
	main.auto_next = false
	main.pov_enabled = false
	main.ai.defense_enabled = false
	main.series.start(0, 30.0)
	main.set_controlled(main.my_id)

func steps() -> Array:
	var out := [
		[4, func():
			check(main.world.get_athlete(main.my_id).role == main.Athlete.Role.QB, "you are the offense's QB")
			main.do_action({"a": "play", "p": "Slants"})],   # breaks the huddle: the offense jogs out
	]
	for f in range(6, 300, 2):   # Z as soon as the offense is set on the line
		out.append([f, func():
			var w = main.world
			if sent or w.huddle != w.Huddle.NONE or main.pres.overlay.status_l.text == "":
				return
			sent = true
			var status: String = main.pres.overlay.status_l.text
			check(status == "Z MOTION", "set on the line, the QB's pill names the motion key (%s)" % status)
			flow._key(KEY_H)
			flow._key(KEY_H)
			wr_id = w.receivers_in_order()[1].id
			check(main.hot_route.target_id == wr_id, "H H points at the right WR")
			start = w.get_athlete(wr_id).position
			for a in w.athletes:
				if a.id != wr_id:
					set_at[a.id] = a.position
			art_key = main.route_art._route_key
			flow._key(KEY_Z)
			check(w.motion_t >= 0.0 and w.motion_id == wr_id and w.phase == w.Phase.PRESNAP,
				"Z sends the picked receiver in motion, no snap")])
	out.append([340, func():
		var w = main.world
		check(sent, "the offense lined up and the QB sent him")
		if not sent:
			return
		var wr = w.get_athlete(wr_id)
		check(wr.position.x < start.x - 2.0 and wr.position.y < start.y, "he jogs back and across, away from the line (%s -> %s)" % [start, wr.position])
		var moved := []
		for id in set_at:
			if w.get_athlete(id).position != set_at[id]:
				moved.append(id)
		check(moved.is_empty(), "everyone else stays set %s" % [moved])
		check(main.pres.overlay.status_l.text == "IN MOTION  ·  SPACE SNAP", "the pill tells the QB to snap (%s)" % main.pres.overlay.status_l.text)
		check(main.route_art._route_key != art_key and main.route_mesh.get_surface_count() > 0, "the route art follows him")
		flow._key(KEY_Z)
		check(w.motion_id == wr_id, "a second Z sends no second man")
		flow._key(KEY_SPACE)
		check(w.phase == w.Phase.LIVE, "Space snaps with him in motion")
		check(absf(w.route_paths[wr_id][0].x - wr.position.x) < 1.5, "his route starts where the motion put him")])
	out.append([360, func():
		flow._force_dead_if_live()
		flow._key(KEY_ENTER)
		var w = main.world
		check(w.phase == w.Phase.PRESNAP and w.motion_t < 0.0, "the next down starts with nobody in motion")])
	return out
