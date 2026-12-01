extends "res://tests/flow/segment.gd"
## #16: a 3v3 game tied when Q4 runs out goes to sudden-death overtime in the real scene:
## the OVERTIME banner and an "OT" scorebug clock, a kickoff to the team that kicked the opening
## kickoff, and the first score (a touchdown, snapped with Space) ends it as FINAL/OT with no try.

func steps() -> Array:
	return [
		[1, func():
			main.opening_kickoff = false
			main.configure(3)
			main.auto_next = false
			main.pov_enabled = false
			main.ai.defense_enabled = false
			main.ai.offense_enabled = false
			var s = main.series
			s.start(1, 40.0)   # team 1 received the opening kickoff, so team 0 gets the OT ball
			s.score = [7, 7]
			s.clock.quarter = 4
			s.clock.remaining = 0.05
			s.clock.running_between_plays = true
			main.set_controlled(main.my_id)],
		[12, func():
			var s = main.series
			check(s.clock.overtime() and not s.is_final(), "a tie at the end of Q4 goes to overtime")
			check(s.last_outcome.get("outcome", "") == "overtime" and s.last_outcome.get("receiving", -1) == 0,
				"OT kickoff to the team that kicked the opening kickoff")
			var ov = main.pres.overlay
			check(ov.banner.visible and ov.banner.text == "OVERTIME", "OVERTIME banner (%s)" % ov.banner.text)
			check(ov.clock_l.text.begins_with("OT "), "scorebug shows OT (%s)" % ov.clock_l.text)
			# Resolve the kickoff as a touchback: team 0's ball at its own 25.
			main.world.kicked = true
			main.world.phase = main.World.Phase.DEAD
			s.last_result = {"type": "touchback", "spot": s.goal() + 5.0, "team": main.world.offense_team}
			main.next_play()
			check(s.downs.offense_team == 0 and s.state == s.State.SCRIMMAGE, "team 0 has the OT ball")],
		[16, func():
			flow._key(KEY_SPACE)
			var w = main.world
			check(w.phase == main.World.Phase.LIVE, "Space snaps the OT play")
			var carrier = w.carrier()
			check(carrier != null and carrier.team == 0, "team 0 carries")
			if carrier != null:
				carrier.position = Vector2(carrier.position.x, main.series.goal() + 2.0)],
		[24, func():
			var s = main.series
			check(main.world.phase == main.World.Phase.DEAD, "touchdown whistle")
			main.next_play()
			check(s.is_final() and s.winner() == 0, "the first OT score wins (%s)" % str(s.score))
			check(s.score == [13, 7], "6 points, no try (%s)" % str(s.score))],
		[30, func():
			check(main.pres.overlay.clock_l.text == "FINAL/OT", "scorebug reads FINAL/OT (%s)" % main.pres.overlay.clock_l.text)],
		# Let the touchdown fireworks (3.5 s) burn out so later segments that count particles start clean (#486).
		[24 + 215, func(): check(main.pres.find_children("*", "CPUParticles3D", true, false).is_empty(), "fireworks gone")],
	]
