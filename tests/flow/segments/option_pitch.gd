extends "res://tests/flow/segment.gd"
## #555 through the real input path: an option. Space snaps, the human QB runs for the edge and
## past the line with the bot pitch man trailing him, then H pitches it back to him.

const BOOK := {"id": "pb555o", "name": "Option Book", "side": "offense", "size": 7, "plays": [
	{"name": "Speed Option", "kind": "run", "formation": 0, "exchange": "option",
		"run": [Vector2(8, -3), Vector2(14, 0), Vector2(14, 14)], "blocks": {}},
]}

var back_id := -1
var pitched_past := false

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
			check(main.world.is_option(), "the option is called")
			back_id = main.world.run_carrier().id
			flow._key(KEY_SPACE)],
		[30, func():
			check(main.world.ball.is_held_by(main.my_id), "the QB has it")
			main.input_override = Vector2(0.6, 1.0).normalized()],   # for the edge, then upfield
	]
	for f in range(32, 160, 2):   # H once he's past the line with the back still behind him
		out.append([f, func():
			var w = main.world
			var qb = w.get_athlete(main.my_id)
			if not pitched_past and w.ball.is_held_by(qb.id) and qb.position.y > w.los_y + 0.5 and w.pitch_receiver(qb.id) != null:
				pitched_past = true
				flow._key(KEY_H)])
	out.append([180, func():
		main.input_override = null
		check(pitched_past, "the QB got past the line with the pitch man still a pitch behind him")
		check(main.world.ball.is_held_by(back_id), "H pitched it back to him")])
	return out
