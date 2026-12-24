extends "res://tests/flow/segment.gd"
## #876: each big-event cue plays from its own event in the real game, and nothing else plays with it.
## A linebacker diving into a QB running straight at him is a big hit (not the plain tackle hit), one
## whistle. A pass to open turf thuds once as an incompletion, with its whistle. A pick plays the
## interception sting over the catch, and running it back plays the touchdown fanfare and a whistle.
## A strip (Tackling.fumble) plays the hit and the fumble sting. A Chaosball held past the pass clock
## explodes. Under an instant replay none of the six sound. A real touchdown under a replay is
## replay_live_touchdown.gd. The dive at a standing carrier (a plain hit) is match_sfx.gd.
## Counts are deltas: main (and its Sfx component) lives across segments.

const T := preload("res://src/sim/tuning.gd")

var sfx
var base := {}
var lb_id := -1

func setup() -> void:
	_fresh(7)
	sfx = main.sfx

func _fresh(size: int, mode := "classic") -> void:
	main.configure(size, "", mode)   # a new AI too: turn the bots off again
	main.ai.defense_enabled = false
	main.ai.offense_enabled = false
	main.pov_enabled = false   # J throws at once
	main.series.start(0, 30.0)
	main.set_controlled(main.my_id)

func _n(cue: String) -> int:
	return sfx.played.get(cue, 0) - base.get(cue, 0)

func _cues() -> String:
	var out := []
	for cue in sfx.CUES:
		if _n(cue) != 0:
			out.append("%s=%d" % [cue, _n(cue)])
	return ", ".join(out)

## Exactly these cues (cue -> times) played since `base`, and no other.
func _only(want: Dictionary) -> bool:
	return sfx.CUES.keys().all(func(cue): return _n(cue) == want.get(cue, 0))

## Everyone but `keep` off to the sideline behind the line, where no pass, rush or block reaches.
func _clear(w, keep: Array) -> void:
	for a in w.athletes:
		if a.id not in keep:
			a.position = Vector2(1.0 + 1.5 * a.team, w.los_y - 4.0 - a.id)

## The snap reached the QB and he's yours.
func _qb_has_it(what: String) -> bool:
	var c = main.world.carrier()
	main.set_controlled(main.my_id)
	check(c != null and c.id == main.my_id and main.world.phase == main.World.Phase.LIVE, "the QB has the snap (%s)" % what)
	return c != null

func steps() -> Array:
	return [
		[2, func(): check(main.world.snap(), "the down snaps from the huddle (big hit)")],
		[40, func():
			var w = main.world
			if not _qb_has_it("big hit"):
				return
			var qb = w.carrier()
			var lb = w.find_role(1, main.Athlete.Role.LB)
			lb_id = lb.id
			_clear(w, [qb.id, lb.id])
			qb.position = Vector2(w.field.width / 2.0, w.los_y - 6.0)
			lb.position = qb.position + Vector2(0, 5.0)   # far enough that the hit doesn't roll a strip (that's a fumble)
			lb.facing = Vector2(0, -1)
			main.input_override = Vector2(0, 1)   # the QB runs straight at him
			base = sfx.played.duplicate()],
		[43, func():
			check(sfx._carrier_vel.y > T.RUN_SPEED - 0.5, "the QB runs at the LB (%s)" % sfx._carrier_vel)
			check(main.world.tackle(lb_id), "the LB dives at him head-on")],
		[70, func():
			main.input_override = null
			check(main.world.phase == main.World.Phase.DEAD and main.last_whistle == "TACKLE", "tackled head-on (%s)" % main.last_whistle)
			check(_only({"big_hit": 1, "whistle": 1}), "a head-on tackle is one big hit, not the plain hit, and one whistle (%s)" % _cues())
			main.next_play()],
		[72, func(): check(main.world.snap(), "the next down snaps (incompletion)")],
		[110, func():
			var w = main.world
			if not _qb_has_it("incompletion"):
				return
			_clear(w, [main.my_id])
			main.aim_point = Vector2(w.field.width / 2.0, w.los_y + 14.0)
			base = sfx.played.duplicate()
			flow._key(KEY_J)
			check(_n("throw") == 1, "J throws to open turf")],
		[230, func():
			check(main.world.phase == main.World.Phase.DEAD and main.last_whistle == "INCOMPLETE", "the pass falls incomplete (%s)" % main.last_whistle)
			check(_only({"throw": 1, "incomplete": 1, "whistle": 1}), "the ball thuds dead once, with one whistle (%s)" % _cues())
			main.next_play()],
		[232, func(): check(main.world.snap(), "the next down snaps (interception)")],
		[270, func():
			var w = main.world
			if not _qb_has_it("interception"):
				return
			var lb = w.get_athlete(lb_id)
			_clear(w, [main.my_id, lb_id])
			main.aim_point = Vector2(w.field.width / 2.0, w.los_y + 14.0)
			base = sfx.played.duplicate()
			flow._key(KEY_J)
			for i in 240:
				if w.ball.state != w.Ball.State.IN_FLIGHT:
					break
				if Vector2(w.ball.position.x, w.ball.position.y).distance_to(w.throw_origin) > 5.0:
					lb.position = Vector2(w.ball.position.x, w.ball.position.y)   # under the ball
				w.step({}, 1.0 / w.Tick.HZ)
			check(w.ball.is_held_by(lb_id), "the LB picks it off")
			check(_only({"throw": 1, "catch": 1, "interception": 1}), "the pick: one catch and one interception sting (%s)" % _cues())
			lb.position = Vector2(w.field.width / 2.0, -2.0)],   # in his end zone: the next tick scores
		[274, func():
			check(main.last_whistle == "TOUCHDOWN", "the pick is run back for a touchdown (%s)" % main.last_whistle)
			check(_only({"throw": 1, "catch": 1, "interception": 1, "touchdown": 1, "whistle": 1}),
				"the touchdown plays one fanfare and one whistle (%s)" % _cues())
			_fresh(7)],
		[276, func(): check(main.world.snap(), "a fresh down snaps (fumble)")],
		[314, func():
			var w = main.world
			if not _qb_has_it("fumble"):
				return
			var qb = w.carrier()
			var lb = w.find_role(1, main.Athlete.Role.LB)
			lb.position = qb.position + Vector2(0, 1.0)
			base = sfx.played.duplicate()
			w._fumble(qb, lb)   # the strip a hard hit can roll (Tackling.fumble), without the dice
			check(w.ball.state == w.Ball.State.LOOSE, "the ball comes loose")
			check(_only({"tackle": 1, "fumble": 1}), "a strip: one hit and one fumble sting (%s)" % _cues())],
		[316, func(): _fresh(3, "chaosball")],   # not on the hit's own frame: that logs engine errors (#918)
		[318, func():
			check(main.world.is_chaos(), "a Chaosball match")
			flow._key(KEY_SPACE)],
		[320, func():
			var w = main.world
			check(w.carrier() != null and w.phase == main.World.Phase.LIVE, "Space snaps (explosion)")
			base = sfx.played.duplicate()
			w.hold_t = T.PASS_CLOCK - 0.02],   # held this long: it blows on the next ticks
		[324, func():
			check(main.last_whistle == "EXPLODE", "held past the pass clock: the ball explodes (%s)" % main.last_whistle)
			check(_only({"explosion": 1, "whistle": 1}), "one explosion and one whistle (%s)" % _cues())
			check(main.toggle_replay() and main.replay_active, "the instant replay opens")
			base = sfx.played.duplicate()
			var d := {"by": 0, "carrier": 1, "team": 0}
			for n in ["incomplete", "tackle", "interception", "touchdown", "fumble", "explode"]:
				sfx.on_world_event(n, d)
			check(_only({}), "nothing sounds under a replay (%s)" % _cues())
			main.toggle_replay()
			check(not main.replay_active, "the replay closes")],
	]
