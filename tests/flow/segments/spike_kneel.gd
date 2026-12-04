extends "res://tests/flow/segment.gd"
## #91: late in Q2 the QB sees the spike / kneel prompt. L spikes (down used at the same spot, the
## clock stopped, SPIKE on the dead-ball line) and N kneels (1 yd lost, KNEEL, the clock runs
## between plays), both through the real key handler and Enter for the next play.

const LEFT := 40.0

func steps() -> Array:
	return [
		[1, func():
			main.opening_kickoff = false
			main.configure(7)
			main.auto_next = false
			main.pov_enabled = false
			main.ai.defense_enabled = false
			var s = main.series
			s.start(0, 40.0)
			s.clock.quarter = 2
			s.clock.remaining = LEFT
			main.set_controlled(main.my_id)],
		[10, func():
			var status = main.pres.overlay.status_l
			check(status.text == "L SPIKE  ·  N KNEEL", "the QB's late-half prompt names the keys (%s)" % status.text)
			flow._key(KEY_L)
			check(main.world.phase == main.World.Phase.DEAD, "L spikes: the play is over at once")],
		[20, func():
			check(main.pres.overlay.status_l.text == "SPIKE", "dead-ball line says SPIKE (%s)" % main.pres.overlay.status_l.text)
			flow._key(KEY_ENTER)
			var s = main.series
			check(s.downs.down == 2 and s.downs.los == 40.0, "spike: 2nd down at the same spot")
			check(not s.clock.running_between_plays and s.clock.remaining == LEFT, "spike: the clock stopped, no time off")],
		[40, func():
			var s = main.series
			check(s.clock.remaining == LEFT, "the clock stays stopped before the next snap")
			flow._key(KEY_N)
			check(main.world.phase == main.World.Phase.DEAD, "N kneels: the play is over at once")
			check(s.clock.running_between_plays, "kneel: the clock keeps running")],
		[50, func():
			check(main.pres.overlay.status_l.text == "KNEEL", "dead-ball line says KNEEL (%s)" % main.pres.overlay.status_l.text)
			flow._key(KEY_ENTER)
			var s = main.series
			check(s.downs.down == 3 and s.downs.los == 39.0, "kneel: 3rd down, 1 yd back")],
		[110, func():
			var s = main.series
			check(s.clock.remaining < LEFT - 0.9, "the clock ran between plays (%.2f)" % s.clock.remaining)],
	]
