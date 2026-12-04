extends RefCounted
## Spike and kneel (#91): the offense QB's pre-snap clock plays on a scrimmage down (never a
## try, a kick call, a kickoff or Chaosball). Each is a snap that ends at once, read by Match
## and the HUD through the usual events, tagged `clock_play`:
## - spike: the ball goes into the turf at the line, an incomplete pass. The down is used and
##   the clock stops (Match "incomplete").
## - kneel: the QB goes down KNEEL_LOSS behind the line, a tackle in bounds, so the clock keeps
##   running between plays (Match._clock_runs_after_tackle).
## Pure: Protocol.apply_action calls run(); the HUD shows prompt() late in a half.

const Athlete := preload("res://src/sim/athlete.gd")
const Clock := preload("res://src/sim/clock.gd")

const KNEEL_LOSS := 1.0
const PROMPT_TIME := Clock.WARNING_TIME   # the HUD hint shows inside the last minute of a half

## `ath` is the offense's QB and may spike or kneel now.
static func can_call(m, ath) -> bool:
	var w = m.world
	return ath != null and ath.team == w.offense_team and ath.role == Athlete.Role.QB \
		and m.state == m.State.SCRIMMAGE and w.phase == w.Phase.PRESNAP \
		and w.kick_play.is_empty() and not w.is_chaos()

## Snap and end the play as `kind` ("spike" / "kneel"). False if it can't be called now.
static func run(m, ath, kind: String) -> bool:
	var w = m.world
	if not kind in ["spike", "kneel"] or not can_call(m, ath) or not w.snap():
		return false
	if w.phase != w.Phase.LIVE and not w.snap():   # a motion play's first snap only sent him in motion (#555)
		return false
	w._snap_to_id = -1   # no snap flight: the play ends now
	if kind == "kneel":
		w.ball.hold(ath.id)
		ath.position.y = w.los_y - KNEEL_LOSS
		w._whistle("tackle", {"by": -1, "carrier": ath.id, "team": ath.team, "clock_play": kind})
		return true
	var at := Vector2(ath.position.x, w.los_y)
	w.ball.holder_id = -1
	w.ball.position = Vector3(at.x, at.y, 0.0)
	w.ball.velocity = Vector3.ZERO
	w.dead_ball_spot = at
	w._end_play()
	w.event.emit("incomplete", {"at": at, "team": ath.team, "clock_play": kind})
	return true

## HUD hint for the local athlete (sim text, Controls.fill names the keys), or "".
static func prompt(m, ath) -> String:
	if not can_call(m, ath) or m.clock.half_remaining() > PROMPT_TIME:
		return ""
	return "{spike} SPIKE  ·  {kneel} KNEEL"
