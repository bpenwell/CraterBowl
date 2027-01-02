extends RefCounted
## The ball off a body: the snap and a pitch flying to their catcher, a pass in the air and who
## catches, deflects or picks it (Chaosball: anyone in reach, bounces and arena walls), and a
## loose ball until someone recovers it. Kicked balls hand off to kicking.gd. The state lives on
## World (ball, _snap_*, bounces, streak, hold_t); this is its rules. Pure: World.step calls in.

const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const Field := preload("res://src/sim/field.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Ball := preload("res://src/sim/ball.gd")
const Kicking := preload("res://src/sim/kicking.gd")

const THROW_CLOCK_SHOWN := 3.0   # s: the HUD counts down the throw clock's last seconds (#956)

## Keep the held ball on its carrier, or on the spot while they huddle.
static func sync_held(w, waiting_at_spot: bool) -> void:
	var ball: Ball = w.ball
	if ball.state != Ball.State.HELD:
		return
	if waiting_at_spot:
		ball.position = Vector3(w.field.width * 0.5, w.los_y, 0.15)
		return
	var holder: Athlete = w.get_athlete(ball.holder_id)
	if holder:
		ball.position = Vector3(holder.position.x, holder.position.y, T.BALL_CARRY_HEIGHT)

static func should_reach(w, a: Athlete, input: Dictionary) -> bool:
	return input.get("reach", false) == true and input.get("block", false) != true \
		and w.phase == w.Phase.LIVE and w.forward_pass_thrown and w.ball.state == Ball.State.IN_FLIGHT \
		and not w.is_chaos() and w.kick_play.is_empty() and not w.snap_in_flight() \
		and a.id != w.last_thrower_id and w.is_eligible_receiver(a) and a.can_act() \
		and a.engaged_with < 0 and a.move_t <= 0.0

static func _reach_bonus(a: Athlete) -> float:
	return T.CATCH_REACH_BONUS if a.reaching else 0.0

static func step_snap(w, dt: float) -> void:
	var ball: Ball = w.ball
	if w._snap_to_id < 0 or ball.state != Ball.State.IN_FLIGHT:
		return
	w._snap_t += dt
	var qb: Athlete = w.get_athlete(w._snap_to_id)
	var k := clampf(w._snap_t / maxf(w._snap_dur, 0.01), 0.0, 1.0)
	# A pitch leads the runner (#556): it heads for where he'll be when it lands, so it flies
	# straight at a running back instead of curving after him. The snap homes (the QB stands).
	var at: Vector2 = qb.position + (qb.velocity * w._snap_dur * (1.0 - k) if w._pitch_by >= 0 else Vector2.ZERO)
	var to := Vector3(at.x, at.y, T.BALL_CARRY_HEIGHT)
	ball.position = w._snap_from.lerp(to, k)
	if k >= 1.0:
		ball.hold(w._snap_to_id)
		w._snap_to_id = -1
		if w._pitch_by >= 0:
			w.event.emit("handoff", {"by": w._pitch_by, "to": qb.id, "pitch": true})
			w._pitch_by = -1
		else:
			w.event.emit("snap_received", {"qb": qb.id})

static func step_flight(w, dt: float) -> void:
	var ball: Ball = w.ball
	if ball.state != Ball.State.IN_FLIGHT or w._snap_to_id >= 0:
		return
	if w.kick_live:
		Kicking.step_air(w, dt)
		return
	ball.velocity.z -= w.gravity() * dt
	ball.position += ball.velocity * dt
	if w.rules["walls"]:
		_wall_bounce(w)
	if try_catch(w):
		return
	if ball.position.z <= 0.0:
		ball.position.z = 0.0
		if w.rules["max_bounces"] > 0:
			w.bounces += 1
			w.event.emit("bounce", {"n": w.bounces})
			if w.bounces < w.rules["max_bounces"]:
				ball.velocity.z = -ball.velocity.z * T.BOUNCE_RESTITUTION
				ball.velocity.x *= T.BOUNCE_FRICTION
				ball.velocity.y *= T.BOUNCE_FRICTION
				return
		ball.velocity = Vector3.ZERO
		w._end_play()
		var at := Vector2(ball.position.x, ball.position.y)
		w.dead_ball_spot = at
		w.event.emit("incomplete", {"at": at, "team": w.last_possession})

## Arena walls (Chaosball): sidelines and back lines reflect the ball; each hit is a bounce.
static func _wall_bounce(w) -> void:
	var ball: Ball = w.ball
	var field: Field = w.field
	var lo := Vector2(0.0, -field.endzone_depth)
	var hi := Vector2(field.width, field.length + field.endzone_depth)
	var hit := false
	if ball.position.x < lo.x or ball.position.x > hi.x:
		ball.position.x = clampf(ball.position.x, lo.x, hi.x)
		ball.velocity.x = -ball.velocity.x * T.BOUNCE_FRICTION
		hit = true
	if ball.position.y < lo.y or ball.position.y > hi.y:
		ball.position.y = clampf(ball.position.y, lo.y, hi.y)
		ball.velocity.y = -ball.velocity.y * T.BOUNCE_FRICTION
		hit = true
	if hit:
		w.bounces += 1
		w.event.emit("bounce", {"n": w.bounces, "wall": true})
		if w.bounces >= w.rules["max_bounces"]:
			ball.velocity = Vector3.ZERO
			w._end_play()
			var at := Vector2(ball.position.x, ball.position.y)
			w.dead_ball_spot = at
			w.event.emit("incomplete", {"at": at, "team": w.last_possession})

## Resolve catches for a ball in flight. Returns true if the play state changed.
static func try_catch(w) -> bool:
	var ball: Ball = w.ball
	var field: Field = w.field
	var z := ball.position.z
	if z < T.CATCH_MIN_HEIGHT or z > T.CATCH_MAX_HEIGHT + T.JUMP_HEIGHT:
		return false
	var bp := Vector2(ball.position.x, ball.position.y)
	var travel := bp.distance_to(w.throw_origin)
	# Not catchable/deflectable until it has left the thrower's immediate area.
	if travel < T.MIN_PASS_TRAVEL:
		return false
	if w.rules["anyone_throws"]:
		return _try_catch_chaos(w)
	var best := [null, null]   # per side: [offense, defense]
	var best_d := [INF, INF]
	var defensive_touch: Athlete
	var defensive_touch_distance := INF
	for a in w.athletes:
		if a.id == w.last_thrower_id or not w.is_eligible_receiver(a) or z > w.catch_ceiling(a):
			continue
		var d: float = a.position.distance_to(bp)
		var side := 0 if a.team == w.offense_team else 1
		var catch_radius := T.CATCH_RADIUS + _reach_bonus(a)
		if side == 1 and d <= catch_radius and d < defensive_touch_distance:
			defensive_touch = a
			defensive_touch_distance = d
		# Defenders contest from slightly further out (body position matters).
		if d > catch_radius + (T.CONTEST_MARGIN if side == 1 else 0.0):
			continue
		if d < best_d[side]:
			best_d[side] = d
			best[side] = a
	var lone_defender: bool = best[0] == null
	if lone_defender:
		if defensive_touch == null:
			return false
		best[1] = defensive_touch
		best_d[1] = defensive_touch_distance
	var at := bp
	var defender_contests: bool = not lone_defender and best[1] != null and best_d[1] <= best_d[0] + T.CONTEST_MARGIN
	var short_pass := travel <= T.BATTED_PASS_MAX_TRAVEL
	var pick_wins_contest := false
	if defender_contests and not short_pass:
		# At joint reach, let the nearer player get their best contact before judging the gap.
		var closer := 0 if best_d[0] <= best_d[1] else 1
		var next_z := z + ball.velocity.z / Tick.HZ
		if next_z <= T.CATCH_MAX_HEIGHT and _pass_is_closing_on(ball, bp, best[closer].position, best_d[closer]):
			return false
		pick_wins_contest = best_d[1] <= T.INT_RADIUS + _reach_bonus(best[1]) and best_d[0] - best_d[1] > T.CONTEST_MARGIN
	if (defender_contests and not pick_wins_contest) or (lone_defender and short_pass):
		w._end_incomplete("breakup", {"by": best[1].id, "at": at})
		return true
	if lone_defender or pick_wins_contest:
		var dfn: Athlete = best[1]
		# A defender outside clean interception reach can still deflect at closest approach.
		if best_d[1] > T.INT_RADIUS + _reach_bonus(dfn):
			if _pass_is_closing_on(ball, bp, dfn.position, best_d[1]):
				return false
			w._end_incomplete("breakup", {"by": dfn.id, "at": at})
			return true
		if field.zone_of(dfn.position) == Field.Zone.OUT_OF_BOUNDS:
			w._end_incomplete("breakup", {"by": dfn.id, "at": at})
			return true
		ball.hold(dfn.id)
		w.last_possession = dfn.team
		w.event.emit("interception", {"by": dfn.id, "at": at, "team": dfn.team})
		return true
	var rx: Athlete = best[0]
	if field.zone_of(rx.position) == Field.Zone.OUT_OF_BOUNDS:
		w._end_incomplete("caught_out_of_bounds", {"by": rx.id, "at": at})
		return true
	ball.hold(rx.id)
	w.event.emit("catch", {"by": rx.id, "at": at})
	return true

static func _pass_is_closing_on(ball: Ball, from: Vector2, player: Vector2, distance: float) -> bool:
	var next := from + Vector2(ball.velocity.x, ball.velocity.y) / Tick.HZ
	var next_z := ball.position.z + ball.velocity.z / Tick.HZ
	return next_z >= T.CATCH_MIN_HEIGHT and next.distance_to(player) < distance

## Chaosball: nearest standing player in reach catches (own pass allowed); no breakups.
static func _try_catch_chaos(w) -> bool:
	var ball: Ball = w.ball
	var bp := Vector2(ball.position.x, ball.position.y)
	var best: Athlete = null
	var best_d := T.CATCH_RADIUS
	for a in w.athletes:
		if not a.can_act() or (a.id == w.last_thrower_id and not w.rules["self_catch"]) or ball.position.z > w.catch_ceiling(a):
			continue
		var d: float = a.position.distance_to(bp)
		if d <= best_d:
			best_d = d
			best = a
	if best == null:
		return false
	var swing: bool = best.team != w.last_possession
	var thrower: int = w.last_thrower_id
	ball.hold(best.id)
	w.last_possession = best.team
	w.hold_t = 0.0
	if swing:
		w.streak = 0
	elif best.id != thrower:
		w.streak += 1                     # self-catches don't farm the streak
		w.event.emit("streak", {"n": w.streak, "team": best.team})
	w.event.emit("interception" if swing else "catch", {"by": best.id, "at": bp, "team": best.team})
	return true

## The pass clocks. Chaosball: the ball explodes in a hogger's hands. Classic (#956, #963): when
## nothing rushes (3v3 has no linemen; a 5v5/7v7 all-coverage call or an AFK human DL) an idle QB
## held a live play (and the match) forever; at throw_clock(w) he is sacked where he stands, a
## tackle with no tackler (as a kneel is). hold_t is on the wire.
static func step_pass_clock(w, dt: float) -> void:
	var c: Athlete = w.carrier()
	if c == null or not (w.is_chaos() or throw_clock_runs(w)):
		return
	w.hold_t += dt
	if not w.is_chaos():
		if w.hold_t >= throw_clock(w):
			w._whistle("tackle", {"by": -1, "carrier": c.id, "team": c.team, "throw_clock": true})
		return
	if w.hold_t >= T.PASS_CLOCK:
		var spot := c.position
		w.dead_ball_spot = spot
		w.dead_ball_team = c.team
		c.recover_t = T.FUMBLE_KNOCKDOWN
		w._end_play()
		var data := {"carrier": c.id, "spot": spot, "team": c.team}
		w.event.emit("explode", data)
		w.event.emit("whistle", data)

## Classic scrimmage down: the offense's QB has the ball behind the line, before any pass or run.
static func throw_clock_runs(w) -> bool:
	var c: Athlete = w.carrier()
	return c != null and c.role == Athlete.Role.QB and c.team == w.offense_team \
		and c.position.y <= w.los_y and w.blocking_zone_active()

## The throw clock's limit: 3v3's short one (no linemen), or the longer backstop behind a pass rush.
static func throw_clock(w) -> float:
	return T.THROW_CLOCK if w.athletes.size() == 6 else T.THROW_CLOCK_RUSH

## Seconds left on the HUD's pass clock (Chaosball) or throw clock (its last THROW_CLOCK_SHOWN s
## only: a warning, not clutter on every pass), -1 while it's hidden.
static func pass_clock_left(w) -> float:
	if w.is_chaos():
		return maxf(0.0, T.PASS_CLOCK - w.hold_t)
	var left: float = throw_clock(w) - w.hold_t
	return maxf(0.0, left) if left <= THROW_CLOCK_SHOWN and throw_clock_runs(w) else -1.0

static func step_loose(w, dt: float) -> void:
	var ball: Ball = w.ball
	if ball.state != Ball.State.LOOSE:
		return
	ball.velocity.z -= T.GRAVITY * dt
	ball.position += ball.velocity * dt
	if ball.position.z <= 0.0:
		ball.position.z = 0.0
		ball.velocity.z = -ball.velocity.z * T.LOOSE_BOUNCE if absf(ball.velocity.z) > 1.0 else 0.0
		var flat := Vector2(ball.velocity.x, ball.velocity.y)
		flat = flat.move_toward(Vector2.ZERO, T.LOOSE_FRICTION * dt)
		ball.velocity.x = flat.x
		ball.velocity.y = flat.y
	var bp := Vector2(ball.position.x, ball.position.y)
	if w.kick_free:
		Kicking.step_free(w, bp, dt)
		return
	if w.field.zone_of(bp) == Field.Zone.OUT_OF_BOUNDS:
		w.dead_ball_spot = bp
		w.dead_ball_team = w.last_possession
		w._end_play()
		var data := {"spot": bp, "team": w.last_possession, "loose": true}
		w.event.emit("out_of_bounds", data)
		w.event.emit("whistle", data)
		return
	if ball.position.z > T.RECOVER_MAX_HEIGHT:
		return
	var best: Athlete = null
	var best_d := T.RECOVER_RADIUS
	for a in w.athletes:
		if not a.can_act():
			continue
		var d: float = a.position.distance_to(bp)
		if d <= best_d:
			best_d = d
			best = a
	if best:
		ball.hold(best.id)
		var data := {"by": best.id, "team": best.team, "turnover": best.team != w.last_possession, "at": bp}
		if w.kick_blocked:   # the first pickup of a blocked kick: a return or the kicker's ball, not a fumble (#607)
			data["blocked_kick"] = true
			w.kick_blocked = false
		w.event.emit("recovery", data)
		w.last_possession = best.team
