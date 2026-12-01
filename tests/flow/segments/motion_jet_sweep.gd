extends "res://tests/flow/segment.gd"
## #555 through the real input path: a playbook whose first play is a jet sweep (WR L in motion
## across, the carrier, the handoff called to the QB's left, snap at 3/4 of the motion). Space
## sends him in motion (no snap yet), the cue snaps, and G hands the ball to the motion man.

const BOOK := {"id": "pb555", "name": "Motion Book", "side": "offense", "size": 7, "plays": [
	{"name": "Jet", "kind": "run", "formation": 0, "exchange": "handoff", "carrier": 1, "side": "left",
		"run": [Vector2(6, -1), Vector2(14, 2), Vector2(14, 14)], "blocks": {},
		"motion": {"slot": 1, "path": [Vector2(8, -1), Vector2(16, -1)], "snap": 0.75}},
]}

var wr_id := -1
var start_x := 0.0
var handed := false

func steps() -> Array:
	var out := [
		[1, func():
			main.configure(7)   # re-arms the playbook's automatic first call (playbook_caller.gd)
			main.pov_enabled = false
			main.ai.defense_enabled = false
			main.playbooks.use_book("offense", BOOK)
			main.series.start(0, 30.0)
			main.set_controlled(main.my_id)],
		[4, func():
			var w = main.world
			check(w.play_name == "Jet" and w.run_carrier() == w.athlete_at_slot(0, 1), "the jet sweep is called: WR L carries")
			wr_id = w.run_carrier().id
			flow._key(KEY_SPACE)
			start_x = w.get_athlete(wr_id).position.x
			check(w.phase == main.World.Phase.PRESNAP and w.motion_t >= 0.0, "Space sends him in motion instead of snapping")],
		[40, func():
			var w = main.world
			check(w.phase == main.World.Phase.PRESNAP and w.get_athlete(wr_id).position.x > start_x + 2.0,
				"still pre-snap, and he's moving across (%.1f yd)" % (w.get_athlete(wr_id).position.x - start_x))],
		[140, func(): check(main.world.phase == main.World.Phase.LIVE, "the snap cue snapped the ball")],
	]
	for f in range(142, 230, 2):   # G as soon as he's at the mesh
		out.append([f, func():
			var w = main.world
			if not handed and w.ball.is_held_by(main.my_id) and w.handoff_receiver(main.my_id) != null:
				handed = true
				flow._key(KEY_G)])
	out.append([240, func(): check(main.world.ball.is_held_by(wr_id), "G handed it to the motion man")])
	return out
