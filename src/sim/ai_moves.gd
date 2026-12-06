extends RefCounted
## #208: bots use the human moves they used to skip, through the same entry points and charges.
## - Carrier (ai.gd, every tick a bot runs with the ball): a tackler diving at him within
##   REACT_RANGE draws a spin away (World.spin: a dive can't tackle a spinning carrier) or a dash
##   off the dive's line (World.evade). Each costs a move charge, as it does for a human, so it's at
##   most two a play plus one per 1 / MOVE_CHARGE_PER_YARD yards run. Not every dive: response() hashes
##   the carrier, the diver and the dive's tick into SPIN_PCT / DASH_PCT / no move, so the same
##   dive always gets the same answer (no RNG state; the determinism test replays it bit for bit).
## - Timeout (main.gd, every host tick of a match): a bot team (no human on it) that trails in the
##   last Clock.WARNING_TIME of a half calls a timeout (Match.call_timeout, the human's rule)
##   whenever the clock runs after a play that ended in bounds.
## Host-side only, like every bot decision.

const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const Clock := preload("res://src/sim/clock.gd")

const REACT_RANGE := 3.0   # yd: a dive this close draws a move (bot dives start inside AI_DIVE_RANGE)
const SPIN_PCT := 25       # % of dives a bot carrier spins away from
const DASH_PCT := 20       # % he dashes off the dive's line; the rest he takes as before
const LOOK := 3.0          # yd: a move whose path would leave the field goes the other way

## A bot carrier's answer to a dive. True = he started a move. `scale` = his team's difficulty
## `moves` knob (BotDifficulty: Easy 0.5, Normal 1, Hard 1.5 times the chances).
static func carrier(world, c, scale := 1.0) -> bool:
	if not world.ball.is_held_by(c.id):
		return false   # a Chaosball dump just left his hands
	for d in world.athletes:
		if d.team == c.team or not d.is_diving():
			continue
		var rel: Vector2 = c.position - d.position
		if rel.length() > REACT_RANGE or d.facing.dot(rel) <= 0.0:   # a dive runs along his facing
			continue   # out of reach, or diving away from him
		match response(c.id, d.id, dive_tick(world, d), scale):
			"spin":
				var e := _escape(world, c, d)
				var right: Vector2 = c.facing.rotated(-deg_to_rad(T.SPIN_ANGLE))   # World.spin's side +1
				var left: Vector2 = c.facing.rotated(deg_to_rad(T.SPIN_ANGLE))
				return world.spin(c.id, 1 if right.dot(e) >= left.dot(e) else -1)
			"dash":
				return world.evade(c.id, false, _escape(world, c, d))
	return false

## "spin", "dash" or "" for one dive, from a hash of who and when (stable for the whole dive).
static func response(carrier_id: int, diver_id: int, tick: int, scale := 1.0) -> String:
	var roll := float(posmod(hash([carrier_id, diver_id, tick]), 100))
	return "spin" if roll < SPIN_PCT * scale else ("dash" if roll < (SPIN_PCT + DASH_PCT) * scale else "")

## The tick a dive ends on: the same on every tick of that dive.
static func dive_tick(world, d) -> int:
	return roundi((world.play_time + d.dive_t) * Tick.HZ)

## Square off the dive's line, on the side he's already drifting to (center of the field when
## he's dead on it), unless that runs him out of bounds.
static func _escape(world, c, d) -> Vector2:
	var e := Vector2(-d.facing.y, d.facing.x)
	var side: float = (c.position - d.position).dot(e)
	if absf(side) < 0.05:
		side = c.velocity.dot(e)
	if absf(side) < 0.05:
		side = (world.field.width * 0.5 - c.position.x) * e.x
	if side < 0.0:
		e = -e
	return e if world.field.in_bounds(c.position + e * LOOK) else -e

## A bot team trailing late stops a running clock. True = it called one.
static func timeout(m, human_ids: Array) -> bool:
	if not m.clock.running_between_plays or m.clock.half_remaining() > Clock.WARNING_TIME:
		return false
	for team in 2:
		if m.score[team] < m.score[1 - team] and not _has_human(m.world, team, human_ids):
			return m.call_timeout(team)
	return false

static func _has_human(world, team: int, human_ids: Array) -> bool:
	for id in human_ids:
		var h = world.get_athlete(id)
		if h != null and h.team == team:
			return true
	return false
