extends "res://tests/flow/segment.gd"
## #779: the FINAL text HUD ends with its own summary, without the live Yard/Speed/Stamina readout
## that a running game appends.

func steps() -> Array:
	return [
		[1, func():
			main.opening_kickoff = false
			main.configure(3)
			main.auto_next = false
			main.series.start(0, 30.0)],
		[4, func():
			check(main.hud.text.find("Yard:") >= 0, "a running game shows the movement readout (%s)" % main.hud.text)
			main.series.score = [7, 0]
			main.series.clock.final = true],
		[8, func():
			check(main.hud.text.begins_with("FINAL: HOME 7 - AWAY 0"), "FINAL HUD (%s)" % main.hud.text)
			check(main.hud.text.find("Yard:") < 0 and main.hud.text.find("Stamina:") < 0, "no movement readout at FINAL (%s)" % main.hud.text)],
	]
