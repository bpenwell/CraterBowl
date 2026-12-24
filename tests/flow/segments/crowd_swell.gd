extends "res://tests/flow/segment.gd"
## #875: the stadium crowd through real plays. The bed loops on the Crowd bus (really playing on the
## dummy audio driver: the segment lifts the --headless silence, and game_flow drains audio before it
## quits). A 3-yd scramble out of bounds doesn't swell it. A touchdown does, twice over (the score, then
## its highlight at the whistle): the level rises over a few frames, louder and brighter, then settles
## back to the bed. A live event under an instant replay doesn't swell it.

var crowd
var base := 0     # crowd.swells before the plays
var peak := 0.0

func setup() -> void:
	main.opening_kickoff = false
	main.configure(7)
	main.auto_next = false
	main.auto_replay = false
	main.ai.defense_enabled = false
	main.ai.offense_enabled = false
	main.pov_enabled = false
	main.series.start(0, 30.0)
	main.set_controlled(main.my_id)
	crowd = main.get_node("Crowd")
	crowd.silent = false
	base = crowd.swells

## Pick the Slants card: both huddles break, so the next frame's Space snaps.
func _break_huddle() -> void:
	var w = main.world
	check(w.huddle == w.Huddle.IN and main.picking_play(), "the down opens in the huddle (crowd)")
	for b in main.pres.overlay.picker_grid.get_children():
		if b.visible and b.text == "Slants":
			b.pressed.emit()
			break
	check(w.huddle == w.Huddle.BREAK, "the pick breaks the huddle (crowd)")

## Space snaps; the sim runs until the QB holds the ball, then until `place` has ended the play.
func _snap_and_run(place: Callable) -> void:
	flow._key(KEY_SPACE)
	var w = main.world
	check(w.phase == main.World.Phase.LIVE, "Space snaps (crowd)")
	for i in 60:
		if w.carrier() != null:
			break
		w.step({}, 1.0 / w.Tick.HZ)
	var c = w.carrier()
	check(c != null, "the QB has the snap (crowd)")
	if c == null:
		return
	place.call(c)
	for i in 30:
		if w.phase == w.Phase.DEAD:
			break
		w.step({}, 1.0 / w.Tick.HZ)
	check(w.phase == w.Phase.DEAD, "the play is over (crowd)")

func steps() -> Array:
	return [
		[2, func():
			var bus := AudioServer.get_bus_index("Crowd")
			check(bus > 0 and AudioServer.get_bus_send(bus) == &"Master", "a Crowd bus sends to Master")
			var s = crowd.bed.stream
			check(s is AudioStreamWAV and s.loop_mode == AudioStreamWAV.LOOP_FORWARD and s.get_length() > 3.0,
				"the bed is a looping stream (%s)" % s)
			check(crowd.bed.bus == &"Crowd" and crowd.bed.playing, "the bed plays on the Crowd bus during the match")
			check(crowd.level == 0.0 and crowd.bed.volume_db == crowd.BED_DB, "it opens at the bed level (%.2f dB)" % crowd.bed.volume_db)
			_break_huddle()],
		[3, func():
			var w = main.world
			_snap_and_run(func(c): c.position = Vector2(-0.5, w.los_y + 3.0))   # out of bounds, 3 yd past the line
			check(main.last_whistle == "OUT OF BOUNDS" and not main.replay.plays.back()["highlight"],
				"a short scramble out of bounds is no highlight (%s)" % main.replay.plays.back()["summary"])
			check(crowd.swells == base and crowd.target == 0.0, "a short gain doesn't swell the crowd (%d)" % (crowd.swells - base))],
		[4, func(): main.next_play()],
		[6, _break_huddle],
		[7, func():
			var w = main.world
			_snap_and_run(func(c): c.position.y = w.field.goal_line_b() + 2.0)   # scores on the next tick
			check(main.last_whistle == "TOUCHDOWN", "touchdown (%s)" % main.last_whistle)
			check(crowd.swells == base + 2 and crowd.target == 1.0,
				"the touchdown swells the crowd, and again as a highlight at the whistle (%d, %.2f)" % [crowd.swells - base, crowd.target])
			check(crowd.level < 0.1, "the swell hasn't jumped in one go (%.2f)" % crowd.level)],
		[22, func():   # a quarter second later
			peak = crowd.level
			check(peak > 0.6 and crowd.bed.volume_db > crowd.BED_DB + 6.0 and crowd.bed.pitch_scale > 1.04,
				"a quarter second later the crowd roars (level %.2f, %.1f dB, pitch %.3f)" % [peak, crowd.bed.volume_db, crowd.bed.pitch_scale])],
		[142, func():   # two seconds on
			check(crowd.level > 0.0 and crowd.level < peak * 0.5, "it is settling back (%.2f from %.2f)" % [crowd.level, peak])],
		[460, func():   # seven and a half seconds after the score
			check(crowd.target == 0.0 and crowd.level == 0.0 and crowd.bed.volume_db == crowd.BED_DB and crowd.bed.pitch_scale == 1.0,
				"back to the bed (level %.3f, %.2f dB)" % [crowd.level, crowd.bed.volume_db])
			check(crowd.bed.playing, "the bed itself plays on")
			main.replay_active = true   # online the live match runs on under an instant replay (#567)
			crowd.on_world_event("touchdown", {})
			main.replay_active = false
			check(crowd.target == 0.0 and crowd.swells == base + 2, "a live event under a replay doesn't swell it")
			crowd.silent = true   # later segments: back to the --headless default
			crowd.bed.stop()],
	]
