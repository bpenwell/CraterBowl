extends "res://tests/flow/segment.gd"
## #152: the hurry-up preset through the real keys. A 3v3 QB snaps (Space) and dives (F): an
## ordinary in-bounds tackle, so the next down lines up HURRY_UP_NEXT_PLAY_DELAY after the whistle
## (not NEXT_PLAY_DELAY) with PLAY :12. The scorebug reads the new down and the play-call menu is
## up; a card is picked, the team jogs out, and Space snaps the called play with time left.

var whistle_at := -1
var lineup_at := -1
var snap_clock := -1.0   # play clock left when the ball was snapped
var auto_snaps := 0
var called := ""

func setup() -> void:
	main.configure(3)
	main.auto_next = true
	main.ai.defense_enabled = false   # nobody tackles the QB before his own dive does
	main.series.hurry_up = true
	main.series.start(0, 20.0)
	main.set_controlled(main.my_id)
	var clock = main.series.clock   # not the series: a lambda holding it from the world's signal is a leak cycle
	main.world.event.connect(func(n, _d):
		if n == "whistle": whistle_at = Engine.get_physics_frames()
		elif n == "snap": snap_clock = clock.play_clock)
	main.series.match_event.connect(func(n, _d):
		if n in ["next_down", "first_down"]: lineup_at = Engine.get_physics_frames()
		elif n == "auto_snap": auto_snaps += 1)

func steps() -> Array:
	return [
		[2, func():
			check(main.world.phase == main.World.Phase.PRESNAP and main.world.ball.is_held_by(main.my_id), "the 3v3 QB holds the ball")
			flow._key(KEY_SPACE)
			check(main.world.phase == main.World.Phase.LIVE, "Space snaps")],
		[3, func(): flow._key(KEY_F)],   # the carrier dives: down where he lands, in bounds
		[110, func():   # the dive lands ~0.4 s in: hurried lineup ~1.4 s, the normal one would be ~2.4 s
			var s = main.series
			var o = main.pres.overlay
			var wait := float(lineup_at - whistle_at) / Engine.physics_ticks_per_second
			check(whistle_at > 0 and absf(wait - main.T.HURRY_UP_NEXT_PLAY_DELAY) < 0.05,
				"the next down lines up %.2f s after the whistle (normal: %.1f s)" % [wait, main.T.NEXT_PLAY_DELAY])
			check(main.world.phase == main.World.Phase.PRESNAP and s.downs.down == 2 and o.down_l.text.begins_with("2ND &"),
				"the scorebug shows the next down: %s" % o.down_l.text)
			var shown: int = s.play_clock_shown()
			check(shown <= 12 and shown >= 10 and o.play_clock_l.text == "PLAY :%02d" % shown, "the hurry-up play clock: %s" % o.play_clock_l.text)
			check(o.picker.visible and main.picking_play(), "the play-call menu is up")
			var card: Button = null
			for b in o.picker_grid.get_children():
				if b.visible and card == null and not b.text in ["Repeat last", "Flip play"]:
					card = b
			check(card != null, "a play card is on the page")
			if card:
				called = card.text
				card.pressed.emit()
			check(main.world.play_name == called and main.world.huddle == main.World.Huddle.BREAK, "picking %s breaks the huddle" % called)],
		[260, func():   # the jog to the line is done well inside the 12 s
			var w = main.world
			check(w.huddle == w.Huddle.NONE, "the offense is set")
			flow._key(KEY_SPACE)
			check(w.phase == w.Phase.LIVE and w.play_name == called, "Space snaps the called play")
			check(snap_clock > 5.0 and auto_snaps == 0, "with %.1f s left on the clock, no auto-snap" % snap_clock)],
	]
