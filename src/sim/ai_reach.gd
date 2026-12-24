extends RefCounted
## #823: bots hold the reach a human holds (#821) on a contested Classic pass. A bot sets the same
## `reach` input; World gates it (BallFlight.should_reach) and applies the same +CATCH_REACH_BONUS
## and CATCH_REACH_SPEED_SCALE run cost, so there is no bot-only rule.
## When: a spot on the ball's path in the next LEAD seconds is contested (a player from each team
## can get a reaching hand on it at that moment, from where his full-speed run carries him; a
## defender's hand includes CONTEST_MARGIN, as in try_catch), and this bot's normal hands
## (CATCH_RADIUS) won't get to it but his reach will. A bot already on track for the ball keeps his
## full speed: reaching would cost him the step the QB's lead counts on. A defender reaches only
## facing the throw; with his back to it he plays the receiver's hands (the man-coverage rule). A
## pass flying past a defender in the lane on its way to an open receiver is not contested.
## Host-side only, like every bot decision; a pure function of world state, so it replays exactly.

const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")

const LEAD := 0.3   # s: how far ahead of the ball a bot starts reaching (the #435 jump's lead)

## Set "reach" on each bot input in `out` whose athlete should reach this tick.
static func apply(world, out: Dictionary) -> void:
	for id in reachers(world):
		if out.has(id):
			out[id]["reach"] = true

## Ids of the bots and humans who need their reach for a contested spot on the pass's path.
static func reachers(world) -> Array:
	var closest := {}   # id -> nearest he gets to a contested spot
	var flight := Vector2(world.ball.velocity.x, world.ball.velocity.y)
	for p in _path(world):
		var near := {}
		var sides := [false, false]
		for a in world.athletes:
			if a.id == world.last_thrower_id or not world.is_eligible_receiver(a) or not a.can_act() \
					or p.z > world.catch_ceiling(a):
				continue
			var side := 0 if a.team == world.offense_team else 1
			if side == 1 and a.facing.dot(flight) >= 0.0:
				continue   # his back is to the throw: he plays the receiver's hands
			var v: Vector2 = a.velocity / T.CATCH_REACH_SPEED_SCALE if a.reaching else a.velocity   # his full-speed run
			var d: float = (a.position + v * p.w).distance_to(Vector2(p.x, p.y))
			if d <= T.CATCH_RADIUS + T.CATCH_REACH_BONUS + (T.CONTEST_MARGIN if side == 1 else 0.0):
				near[a.id] = d
				sides[side] = true
		if sides[0] and sides[1]:
			for id in near:
				closest[id] = minf(closest.get(id, INF), near[id])
	return closest.keys().filter(func(id): return closest[id] > T.CATCH_RADIUS)

## The ball's catchable spots over the next LEAD seconds as (x, y, z, t), integrated like
## BallFlight.step_flight. Spots inside MIN_PASS_TRAVEL or under CATCH_MIN_HEIGHT are left out.
static func _path(world) -> Array:
	var pos: Vector3 = world.ball.position
	var vel: Vector3 = world.ball.velocity
	var out := []
	for k in range(1, ceili(LEAD * Tick.HZ) + 1):
		vel.z -= world.gravity() * Tick.DT
		pos += vel * Tick.DT
		if pos.z < T.CATCH_MIN_HEIGHT:
			break
		if Vector2(pos.x, pos.y).distance_to(world.throw_origin) >= T.MIN_PASS_TRAVEL:
			out.append(Vector4(pos.x, pos.y, pos.z, k * Tick.DT))
	return out
