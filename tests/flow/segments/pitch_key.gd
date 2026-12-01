extends "res://tests/flow/segment.gd"
## #556: H pitches through the real input path, on a plain call (Inside Zone is a handoff call,
## not a drawn pitch): the toss goes to the back, his view reaches for it, and he has the ball.

var back_id := -1

func steps() -> Array:
	return [
		[1, func():
			main.pov_enabled = false
			main.ai.defense_enabled = false
			main.series.start(0, 30.0)
			main.set_controlled(main.my_id)],
		[4, func():
			check(main.do_action({"a": "play", "p": "Inside Zone"}), "the QB calls Inside Zone")
			check(not main.world.is_pitch(), "a handoff call, not a pitch call")
			flow._key(KEY_SPACE)],
		[34, func():
			var w = main.world
			back_id = w.find_role(w.offense_team, main.Athlete.Role.RB).id
			var to = w.pitch_receiver(main.my_id)
			check(w.ball.is_held_by(main.my_id) and to != null and to.id == back_id, "the back is the pitch target")
			flow._key(KEY_H)
			check(w.snap_in_flight(), "H tosses it")],
		[38, func(): check(main.views[back_id].exchange_point != Vector3.INF, "the back reaches for the toss")],
		[60, func():
			check(main.world.ball.is_held_by(back_id), "H pitched it to the back")
			check(main.views[back_id].exchange_point == Vector3.INF and main.pres.exchange.from < 0, "the reach ends with the catch")],
	]
