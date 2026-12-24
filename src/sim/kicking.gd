extends RefCounted
## Kick plays (B09/C02): the punt / field goal call, kickoff alignment, the kick itself, and the
## kicked ball until someone possesses it or the play is dead (fair catches #189, blocks #607).
## Kicks always travel +y (the kicking team is the world offense). The state (kick_play, kicked,
## kick_live, kick_free, ...) lives on World; this is its rules. Pure: World.call_kick,
## setup_kickoff and kick call in; ball_flight.gd calls step_air() and step_free().

const T := preload("res://src/sim/tuning.gd")
const Field := preload("res://src/sim/field.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Ball := preload("res://src/sim/ball.gd")

## Presnap: offense calls a punt / field goal ("" = run a normal play). The kicker
## backs up to punt/hold depth and the return team drops a returner deep on punts.
static func call_kick(w, kind: String) -> bool:
	if w.phase != w.Phase.PRESNAP or w.is_chaos() or not w.KICK_CALLS.has(kind) or w.kick_play == "kickoff":
		return false
	w.kick_play = kind
	var field: Field = w.field
	var k: Athlete = w.kicker()
	var c: Athlete = w.find_role(w.offense_team, Athlete.Role.C)
	if k and c:   # 3v3 has no snapper: the QB kicks from where he stands
		var depth: float = {"punt": T.PUNT_DEPTH, "fg": T.FG_HOLD_DEPTH}.get(kind, w.FORMATION_DEPTH[Athlete.Role.QB])
		w.set_spot(k, Vector2(field.width / 2.0, w.los_y - depth))
	var ret: Athlete = w.returner()
	if ret:
		var deep: float = w.los_y + (T.PUNT_RETURNER_DEPTH if kind == "punt" else w.FORMATION_DEPTH.get(ret.role, 12.0))
		ret.position = Vector2(field.width / 2.0 if kind == "punt" else ret.home_x, minf(deep, field.length + field.endzone_depth * 0.5))
	w._sync_ball()
	return true

## How deep a role plays on returns: a safety, else a corner, else a linebacker, else anyone.
static func return_rank(role: int) -> int:
	return {Athlete.Role.S: 3, Athlete.Role.CB: 2, Athlete.Role.LB: 1}.get(role, 0)

## Kickoff alignment: kicker on the tee at the LOS with the coverage spread
## beside him; the return team lines up 12+ yd off with a returner deep.
static func setup_kickoff(w, los: float) -> void:
	w.setup_formation(los)
	w.kick_play = "kickoff"
	var field: Field = w.field
	var cx := field.width / 2.0
	var k: Athlete = w.kicker()
	var cover: Array = []
	var ret: Athlete = w.returner()
	var front: Array = []
	for a in w.athletes:
		if a.team == w.offense_team and a != k:
			cover.append(a)
		elif a.team != w.offense_team and a != ret:
			front.append(a)
	# Front row + two deep returners (one deep man in 3v3).
	var ret2: Athlete = null
	if front.size() >= 3:
		front.sort_custom(func(p, q): return return_rank(p.role) > return_rank(q.role) or (return_rank(p.role) == return_rank(q.role) and p.id < q.id))
		ret2 = front.pop_front()
	cover.sort_custom(func(p, q): return p.home_x < q.home_x)
	front.sort_custom(func(p, q): return p.home_x < q.home_x)
	for i in cover.size():
		cover[i].position = Vector2(_spread(field, i, cover.size()), los - 1.0)
	for i in front.size():
		front[i].position = Vector2(_spread(field, i, front.size()), los + 12.0 + 6.0 * (i % 2))
	var deep := field.length * (1.0 - T.KICKOFF_RETURNER_DEPTH)
	if ret:
		ret.position = Vector2(cx if ret2 == null else cx - field.width * 0.15, deep)
	if ret2:
		ret2.position = Vector2(cx + field.width * 0.15, deep)
	if k:
		k.position = Vector2(cx, los - 3.0)
		w.ball.hold(k.id)
	w._sync_ball()

static func _spread(field: Field, i: int, n: int) -> float:
	var margin := minf(4.0, field.width * 0.1)
	return lerpf(margin, field.width - margin, (i + 0.5) / float(n))

## Kick from the holder toward `target` (field plane) with meter power 0..1.
## Kickoff: from presnap (this starts the play). Punt/FG: live, behind the LOS.
static func kick(w, id: int, target: Vector2, power: float) -> bool:
	var a: Athlete = w.get_athlete(id)
	if a == null or w.kick_play == "" or w.kicked or not w.ball.is_held_by(id) or a.team != w.offense_team:
		return false
	if w.kick_play == "kickoff":
		if w.phase != w.Phase.PRESNAP or w.kick_locked:
			return false
		w._go_live()
		w.play_time = 0.0
		w.event.emit("snap", {"qb": id})
	elif w.phase != w.Phase.LIVE or w.forward_pass_thrown or a.position.y > w.los_y:
		return false
	var ball: Ball = w.ball
	ball.state = Ball.State.IN_FLIGHT
	ball.holder_id = -1
	ball.position = Vector3(a.position.x, a.position.y, T.KICK_HEIGHT)
	ball.velocity = launch_velocity(w.kick_play, a.position, target, power)
	w.kicked = true
	w.kick_live = true
	w.kick_free = true
	w.kick_spot = a.position
	w.forward_pass_thrown = true   # no throws after a kick
	w.last_thrower_id = id
	w.last_possession = a.team
	w.throw_origin = a.position
	w.event.emit("kick", {"by": id, "kind": w.kick_play, "power": power, "target": target})
	return true

## Launch velocity of a kick: fixed angle per kind, speed from the meter, forward only.
static func launch_velocity(kind: String, from: Vector2, target: Vector2, power: float) -> Vector3:
	var dir := target - from
	dir = dir.normalized() if dir.length() > 0.01 else Vector2(0, 1)
	if dir.y < 0.2:   # kicks go forward
		dir = Vector2(signf(dir.x), 0.2).normalized()
	var ang := deg_to_rad(T.KICK_ANGLE.get(kind, 45.0))
	var speed := lerpf(T.KICK_SPEED_MIN, T.KICK_SPEED_MAX, clampf(power, 0.0, 1.0))
	return Vector3(dir.x * speed * cos(ang), dir.y * speed * cos(ang), speed * sin(ang))

## Kick speed needed to carry `dist` yd and be `h` yd high there (for bots).
static func power_for(kind: String, dist: float, h: float, g: float) -> float:
	var ang := deg_to_rad(T.KICK_ANGLE[kind])
	var denom := 2.0 * cos(ang) * cos(ang) * (dist * tan(ang) - h)
	if denom <= 0.0:
		return 2.0
	var v := sqrt(g * dist * dist / denom)
	return (v - T.KICK_SPEED_MIN) / (T.KICK_SPEED_MAX - T.KICK_SPEED_MIN)

## Kick in the air: block window near the kicker, uprights for field goals,
## fair fielding by the return team for punts/kickoffs, then a live bounce.
static func step_air(w, dt: float) -> void:
	var ball: Ball = w.ball
	var field: Field = w.field
	var prev := ball.position
	ball.velocity.z -= w.gravity() * dt
	ball.position += ball.velocity * dt
	var bp := Vector2(ball.position.x, ball.position.y)
	var travel := bp.distance_to(w.kick_spot)
	if w.kick_play != "kickoff" and travel <= T.KICK_BLOCK_WINDOW and ball.position.z <= T.KICK_BLOCK_HEIGHT:
		for a in w.athletes:
			# A rusher mid-dive can block (#887), like a diving defender breaking up a pass; one lying
			# on the ground (after a dive, a cut or a knockdown) can't.
			if a.team != w.offense_team and not a.is_grounded() and a.position.distance_to(bp) <= T.KICK_BLOCK_REACH:
				block_kick(w, a)
				return
	if w.kick_play == "fg":
		var py := field.posts_y()
		if prev.y < py and ball.position.y >= py:
			var k := (py - prev.y) / maxf(ball.position.y - prev.y, 0.0001)
			var x := lerpf(prev.x, ball.position.x, k)
			var z := lerpf(prev.z, ball.position.z, k)
			var good := absf(x - field.width / 2.0) <= field.upright_span() / 2.0 and z >= T.CROSSBAR_HEIGHT
			dead(w, "field_goal", Vector2(x, py), {"good": good, "distance": py - w.kick_spot.y})
			return
		if ball.position.z <= 0.0:
			dead(w, "field_goal", bp, {"good": false, "distance": field.posts_y() - w.kick_spot.y})
		return
	# Punt / kickoff: sails past the end line -> touchback.
	if ball.position.y > field.length + field.endzone_depth:
		dead(w, "touchback", bp, {})
		return
	if travel > T.KICK_BLOCK_WINDOW and ball.position.z >= T.CATCH_MIN_HEIGHT and ball.position.z <= T.CATCH_MAX_HEIGHT:
		var best: Athlete = null
		var best_d := T.CATCH_RADIUS
		for a in w.athletes:
			if a.team == w.offense_team or not a.can_act():
				continue
			var d: float = a.position.distance_to(bp)
			if d <= best_d:
				best_d = d
				best = a
		if best:
			field_kick(w, best, bp, true)
			return
	if ball.position.z <= 0.0:
		ball.position.z = 0.0
		w.kick_live = false
		if field.zone_of(bp) == Field.Zone.OUT_OF_BOUNDS or bp.x < 0.0 or bp.x > field.width:
			dead(w, "touchback" if bp.y > field.length else "kick_out_of_bounds", bp, {})
			return
		if bp.y > field.length:
			dead(w, "touchback", bp, {})
			return
		ball.state = Ball.State.LOOSE
		ball.velocity = Vector3(ball.velocity.x * 0.55, ball.velocity.y * 0.55, absf(ball.velocity.z) * T.LOOSE_BOUNCE)
		w.event.emit("kick_land", {"at": bp})

## The return team gets the ball (catch in the air or a clean pickup).
## After a fair-catch signal there is no return: the signaler's catch in the air is
## a fair catch, and any other return-team possession (a teammate's catch, or a
## pickup after a muff) is dead where it happened, as in the NFL.
static func field_kick(w, a: Athlete, bp: Vector2, in_air := false) -> void:
	w.kick_live = false
	w.kick_free = false
	if a.position.y > w.field.length:
		w.ball.state = Ball.State.DEAD   # fielded in the end zone: downed for a touchback
		dead(w, "touchback", a.position, {"by": a.id})
		return
	if w.fair_catch_id >= 0:
		w.ball.hold(a.id)
		w.last_possession = a.team
		var fair: bool = in_air and a.id == w.fair_catch_id
		dead(w, "fair_catch" if fair else "kick_downed", a.position, {"by": a.id, "fair_catch": fair})
		return
	w.ball.hold(a.id)
	w.last_possession = a.team
	w.event.emit("kick_catch", {"by": a.id, "team": a.team, "at": bp})

static func block_kick(w, a: Athlete) -> void:
	var ball: Ball = w.ball
	w.kick_live = false
	w.kick_free = false
	w.kick_blocked = true
	w.fair_catch_id = -1   # a blocked kick is a loose ball; the signal no longer applies
	ball.state = Ball.State.LOOSE
	var side := signf(ball.position.x - a.position.x)
	ball.velocity = Vector3(side * 2.5, -absf(ball.velocity.y) * 0.25 - 2.0, 3.0)
	ball.position.z = maxf(ball.position.z, T.RECOVER_MAX_HEIGHT + 0.2)   # pops up: a live scramble, not an instant pickup
	w.last_possession = w.offense_team
	w.event.emit("kick_blocked", {"by": a.id, "team": a.team, "at": Vector2(ball.position.x, ball.position.y)})

## A kicked ball on the ground that nobody has possessed yet.
static func step_free(w, bp: Vector2, dt: float) -> void:
	var ball: Ball = w.ball
	var field: Field = w.field
	if bp.x < 0.0 or bp.x > field.width or field.zone_of(bp) == Field.Zone.OUT_OF_BOUNDS:
		dead(w, "touchback" if bp.y > field.length else "kick_out_of_bounds", bp, {})
		return
	if bp.y > field.length:
		dead(w, "touchback", bp, {})
		return
	if Vector2(ball.velocity.x, ball.velocity.y).length() < 0.3 and ball.position.z <= 0.01:
		w._kick_rest_t += dt
		if w._kick_rest_t >= T.KICK_REST_TIME:
			dead(w, "kick_downed", bp, {})
			return
	if ball.position.z > T.RECOVER_MAX_HEIGHT:
		return
	var best: Athlete = null
	var best_d := T.RECOVER_RADIUS
	for a in w.athletes:
		if a.can_act() and a.position.distance_to(bp) <= best_d:
			best_d = a.position.distance_to(bp)
			best = a
	if best == null:
		return
	if best.team != w.offense_team:
		field_kick(w, best, bp)
	elif w.onside and w.kick_play == "kickoff" and bp.y - w.kick_spot.y >= T.ONSIDE_MIN_TRAVEL:
		w.kick_free = false
		ball.hold(best.id)
		w.last_possession = best.team
		w.event.emit("recovery", {"by": best.id, "team": best.team, "turnover": false, "onside": true})
	else:
		dead(w, "kick_downed", bp, {"by": best.id})   # kicking team downs it

## Kick play over. `reason`: field_goal, touchback, kick_out_of_bounds, kick_downed, fair_catch.
static func dead(w, reason: String, at: Vector2, extra: Dictionary) -> void:
	w.kick_live = false
	w.kick_free = false
	w.ball.velocity = Vector3.ZERO
	w._end_play()
	w.dead_ball_spot = at
	w.dead_ball_team = w.offense_team
	var data := {"spot": at, "team": w.offense_team, "kind": w.kick_play}
	data.merge(extra)
	w.event.emit(reason, data)
	w.event.emit("whistle", data)
