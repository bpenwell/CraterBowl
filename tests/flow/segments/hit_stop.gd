extends "res://tests/flow/segment.gd"
## #38: hit-stop and screenshake in the real game (components/juice.gd). A QB running (through the
## input path) into a linebacker's head-on dive is a big hit: the picture holds about 0.1 s (the
## tackler stops processing and stays put; the carrier goes down on his own contact freeze, never held,
## so the replay records his fall as drawn) while the sim runs on (the whistle clock keeps counting),
## then lets go, and the camera shake it kicked settles to zero. The crowd swells on it. A dive at a standing
## carrier is an ordinary tackle: no hold, no shake. With Screen shake off the same big hit (its sound
## still plays) holds and shakes nothing. A touchdown only shakes; a strip holds everyone but the carrier
## going down and shakes; an event under an instant replay kicks nothing. Math and the setting: tests/test_juice.gd.

const T := preload("res://src/sim/tuning.gd")

var juice
var crowd
var kicks := {}
var swells := 0
var sfx_base := {}
var lb_id := -1
var qb_id := -1
var held := 0          # frames the hold was seen
var held_at := []      # [lb view position, whistle_t] on the second held frame
var still := true      # the held tackler never moved
var stopped := true    # and never processed
var qb_free := true    # the carrier going down was never held, and froze on his own contact frame
var whistle_moved := false
var let_go := false    # seen running again after the hold

func setup() -> void:
	_fresh()
	juice = main.get_node("Juice")
	crowd = main.get_node("Crowd")

func _fresh() -> void:
	main.configure(7)   # a new AI too: turn the bots off again
	main.ai.defense_enabled = false
	main.ai.offense_enabled = false
	main.pov_enabled = false
	main.series.start(0, 30.0)
	main.set_controlled(main.my_id)

func _base() -> void:
	kicks = juice.kicks.duplicate()
	swells = crowd.swells
	sfx_base = main.sfx.played.duplicate()

func _kicked(m: String) -> int:
	return juice.kicks.get(m, 0) - kicks.get(m, 0)

func _no_kick() -> bool:
	return juice.kicks == kicks and not juice.holding() and juice.shake == 0.0

## The snap reached the QB and he's yours.
func _qb_has_it(what: String) -> bool:
	var c = main.world.carrier()
	main.set_controlled(main.my_id)
	check(c != null and c.id == main.my_id and main.world.phase == main.World.Phase.LIVE, "the QB has the snap (%s)" % what)
	return c != null

## Past the line (no sack), the QB runs straight at a linebacker 5 yd downfield facing him.
func _head_on(what: String) -> void:
	var w = main.world
	if not _qb_has_it(what):
		return
	var qb = w.carrier()
	var lb = w.find_role(1, main.Athlete.Role.LB)
	qb_id = qb.id
	lb_id = lb.id
	for a in w.athletes:   # everyone else off to the sideline
		if a.id not in [qb.id, lb.id]:
			a.position = Vector2(1.0 + 1.5 * a.team, w.los_y - 4.0 - a.id)
	qb.position = Vector2(w.field.width / 2.0, w.los_y + 2.0)
	lb.position = qb.position + Vector2(0, 5.0)
	lb.facing = Vector2(0, -1)
	main.input_override = Vector2(0, 1)   # the QB runs straight at him
	_base()

## Every frame around the big hit: while the hold is up, the tackler stays put and doesn't process;
## the carrier isn't held (tackle_fall.gd holds his contact frame, replay_fall.gd records his fall).
## From its second frame: on the first, the tick that kicked it has just synced the views to the sim
## (the hold puts them back where they were drawn when the next frame draws).
func _watch() -> void:
	var lb_v = main.views[lb_id]
	var qb_v = main.views[qb_id]
	if juice.holding():
		held += 1
		if held == 2:
			held_at = [lb_v.position, main.whistle_t]
			qb_free = qb_free and qb_v.fall.holding()
		elif held > 2:
			still = still and lb_v.position == held_at[0]
			whistle_moved = main.whistle_t > held_at[1]
		stopped = stopped and lb_v.process_mode == Node.PROCESS_MODE_DISABLED
		qb_free = qb_free and qb_v.is_falling() and qb_v.process_mode == Node.PROCESS_MODE_INHERIT
	elif held > 0:
		let_go = lb_v.process_mode == Node.PROCESS_MODE_INHERIT and qb_v.process_mode == Node.PROCESS_MODE_INHERIT

func steps() -> Array:
	var s := [
		[2, func(): check(main.world.snap(), "the down snaps (big hit)")],
		[40, func(): _head_on("big hit")],
		[43, func():
			check(main.sfx._carrier_vel.y > T.RUN_SPEED - 0.5, "the QB runs at the LB (%s)" % main.sfx._carrier_vel)
			check(main.world.tackle(lb_id), "the LB dives at him head-on")],
	]
	for f in range(44, 80):
		s.append([f, _watch])
	s += [
		[80, func():
			main.input_override = null
			check(main.world.phase == main.World.Phase.DEAD and main.last_whistle == "TACKLE", "tackled head-on (%s)" % main.last_whistle)
			check(main.sfx.played.get("big_hit", 0) == sfx_base.get("big_hit", 0) + 1, "it is a big hit (its sound played)")
			check(_kicked("big_hit") == 1, "the big hit kicks the hit-stop and shake once (%s)" % juice.kicks)
			check(held >= 5 and held <= 8, "the picture holds about 0.1 s (%d frames)" % held)
			check(still and stopped, "the held tackler stays put and stops processing (%s, %s)" % [still, stopped])
			check(qb_free, "the carrier goes down unheld, on his own contact freeze")
			check(whistle_moved, "the sim runs on under the hold (the whistle clock counts: %.3f at its 2nd frame)" % (held_at[1] if held_at.size() > 1 else -1.0))
			check(let_go and not juice.holding(), "then it lets go and the views run again")
			check(juice.shake > 0.0, "the shake is still settling (%.3f)" % juice.shake)
			check(crowd.swells == swells + 1, "the crowd swells on the big hit (%d)" % (crowd.swells - swells))],
		[120, func():
			check(juice.shake == 0.0, "the shake settled to zero within a second")
			main.next_play()],
		[122, func(): check(main.world.snap(), "the next down snaps (ordinary tackle)")],
		[160, func():
			var w = main.world
			if not _qb_has_it("ordinary tackle"):
				return
			var qb = w.carrier()
			var lb = w.get_athlete(lb_id)
			qb.position = Vector2(w.field.width / 2.0, w.los_y + 2.0)   # past the line: no sack (a highlight)
			lb.position = qb.position + Vector2(0, 1.0)
			lb.facing = Vector2(0, -1)
			qb.velocity = Vector2.ZERO
			_base()
			check(w.tackle(lb_id), "the LB dives at a standing QB")],
		[190, func():
			check(main.world.phase == main.World.Phase.DEAD and main.last_whistle == "TACKLE", "tackled standing (%s)" % main.last_whistle)
			check(main.sfx.played.get("tackle", 0) == sfx_base.get("tackle", 0) + 1, "an ordinary tackle (the plain hit)")
			check(_no_kick(), "no hold and no shake on an ordinary tackle (%s, %.3f)" % [juice.kicks, juice.shake])
			check(crowd.swells == swells, "and no crowd swell")
			main.next_play()],
		[192, func(): check(main.world.snap(), "the next down snaps (Screen shake off)")],
		[230, func():
			main.ctx.screen_shake = false   # Settings → Camera "Screen shake and hit-stop" off
			_head_on("Screen shake off")],
		[233, func(): check(main.world.tackle(lb_id), "the LB dives at him head-on again")],
		[270, func():
			main.input_override = null
			check(main.sfx.played.get("big_hit", 0) == sfx_base.get("big_hit", 0) + 1, "a big hit again (its sound played)")
			check(_no_kick(), "Screen shake off: no hold and no shake (%s, %.3f)" % [juice.kicks, juice.shake])
			main.ctx.screen_shake = true
			main.next_play()],
		[272, func(): check(main.world.snap(), "the next down snaps (touchdown)")],
		[310, func():
			if _qb_has_it("touchdown"):
				_base()
				main.world.carrier().position.y = main.world.field.goal_line_b() + 2.0],   # scores on the next tick
		[312, func():
			check(main.last_whistle == "TOUCHDOWN", "touchdown (%s)" % main.last_whistle)
			check(_kicked("touchdown") == 1 and not juice.holding() and juice.shake > 0.0, "a touchdown shakes, no hold (%s)" % juice.kicks)],
		[314, func(): _fresh()],
		[316, func(): check(main.world.snap(), "a fresh down snaps (fumble)")],
		[354, func():
			var w = main.world
			if not _qb_has_it("fumble"):
				return
			var qb = w.carrier()
			var lb = w.find_role(1, main.Athlete.Role.LB)
			lb.position = qb.position + Vector2(0, 1.0)
			_base()
			w._fumble(qb, lb)   # the strip a hard hit can roll (Tackling.fumble), without the dice
			check(w.ball.state == w.Ball.State.LOOSE, "the ball comes loose")
			check(_kicked("fumble") == 1 and juice.holding() and juice.shake > 0.0, "a strip holds and shakes (%s)" % juice.kicks)
			check(main.views[qb.id].is_falling() and main.views[qb.id].process_mode == Node.PROCESS_MODE_INHERIT
				and main.views[lb.id].process_mode == Node.PROCESS_MODE_DISABLED, "all but the stripped carrier going down")],
		[358, func():   # not on the hit's own frame: that logs engine errors (#918)
			_fresh()
			check(not juice.holding(), "a new match lets go of any hold")
			_base()
			main.replay_active = true   # online the live match runs on under an instant replay (#567)
			for n in ["touchdown", "interception", "fumble"]:
				juice.on_world_event(n, {})
			main.replay_active = false
			check(juice.kicks == kicks and not juice.holding(), "nothing kicks under a replay")],
	]
	return s
