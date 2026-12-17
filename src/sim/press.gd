extends RefCounted
## DB press / jam at the line (#35; how it plays: docs/features/defense.md "Press and jam").
## Pure and deterministic; World.step calls step() every tick, host-side like every hit.
## - A defender (LB, CB, S) who presses Grab in live play, before a pass and before the ball is
##   run past the line, winds up for JAM_WINDUP: hands up (he shows `blocking`, which rides the
##   snapshot, so the receiver sees it coming). One try a play.
## - When the windup ends, the nearest receiver within JAM_REACH and no deeper than JAM_DEPTH past
##   the LOS takes the jam: a STUMBLE (Athlete.trip) and his speed cut to JAM_KNOCK.
## - The receiver's counter is a release move: a dash or spin going at that moment beats the jam,
##   and the defender stumbles instead. Nobody in reach: the defender bobbles (a whiff).
## Emits "jam" {by, id, outcome}: outcome "jam" / "release" / "whiff" (id -1 on a whiff).
## Bots: bot_input() for a defender in coverage (profile "jam"), release() for a receiver (profile "release").

const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const Athlete := preload("res://src/sim/athlete.gd")

const JAMMERS := [Athlete.Role.LB, Athlete.Role.CB, Athlete.Role.S]

static func windup_ticks() -> int:
	return roundi(T.JAM_WINDUP * Tick.HZ)

## Jams are on: live, the defense defending, no pass thrown and no run past the line yet.
static func open(w) -> bool:
	return w.phase == w.Phase.LIVE and not w.forward_pass_thrown and not w.ball_crossed_los \
		and w.kick_play.is_empty() and not w.is_chaos() and w.possession_team() == w.offense_team

static func can_jam(w, a) -> bool:
	return a.team != w.offense_team and a.role in JAMMERS and not a.jam_used and a.can_act() \
		and a.engaged_with < 0 and a.move_t <= 0.0 and not a.is_jumping()

## The receiver `a`'s jam would hit now: the nearest one in reach and in the zone, else null.
## One in a dash or spin counts out to twice the reach: his release took him past the hands.
static func target(w, a):
	var best = null
	var bd := INF
	for r in w.athletes:
		if r.team != w.offense_team or r.role == Athlete.Role.QB or not w.is_eligible_receiver(r) \
				or w.ball.is_held_by(r.id) or not r.can_act() or r.is_jumping() or r.trip_immune_t > 0.0 or r.position.y > w.los_y + T.JAM_DEPTH:
			continue
		var d: float = r.position.distance_to(a.position)
		if d <= T.JAM_REACH * (2.0 if r.move_t > 0.0 else 1.0) and d < bd:
			bd = d
			best = r
	return best

static func step(w, inputs: Dictionary, _dt: float) -> void:
	var live := open(w)
	for a in w.athletes:
		var held: bool = inputs.get(a.id, {}).get("block", false) == true
		var pressed: bool = held and not a.jam_held
		a.jam_held = held
		if not live:
			a.jam_ticks = 0
		elif a.jam_ticks > 0:
			a.jam_ticks -= 1
			a.blocking = a.jam_ticks > 0
			if a.jam_ticks == 0:
				_land(w, a)
		elif pressed and can_jam(w, a):
			a.jam_used = true
			a.jam_ticks = windup_ticks()
			a.blocking = true

static func _land(w, a) -> void:
	var r = target(w, a)
	if r == null:
		if not a.is_stumbling():   # a whiff never downgrades a stumble he is already in
			a.trip(Athlete.Stumble.BOBBLE)
		w.event.emit("jam", {"by": a.id, "id": -1, "outcome": "whiff"})
	elif r.move_t > 0.0:   # dashing or spinning: he released through it
		a.trip(Athlete.Stumble.STUMBLE)
		w.event.emit("jam", {"by": a.id, "id": r.id, "outcome": "release"})
	else:
		r.trip(Athlete.Stumble.STUMBLE)
		r.velocity *= T.JAM_KNOCK
		r.jammed = true
		w.event.emit("jam", {"by": a.id, "id": r.id, "outcome": "jam"})

## Bot defender `a` in coverage: on `chance` of plays (hashed with the play serial: same play, same answer; a repeat from the same spot rolls again) he takes
## the nearest receiver within JAM_ENGAGE at the line, steps to where the receiver is going and
## presses Grab once he is within JAM_REACH + JAM_BOT_LEAD, chasing that spot through the windup.
## Only for JAM_BOT_WINDOW after the snap; then (or with no try left, the zone closed, nobody
## close, or not this play) {} = play the assignment as usual.
static func bot_input(w, a, chance: float) -> Dictionary:
	if chance <= 0.0 or a.role != Athlete.Role.CB or w.play_time > T.JAM_BOT_WINDOW or not open(w) or not (a.jam_ticks > 0 or can_jam(w, a)):
		return {}
	var r = null
	var rd := T.JAM_ENGAGE
	for o in w.athletes:
		if o.team == w.offense_team and o.role != Athlete.Role.QB and w.is_eligible_receiver(o) and not w.ball.is_held_by(o.id) \
				and o.position.y <= w.los_y + T.JAM_DEPTH and o.position.distance_to(a.position) < rd:
			rd = o.position.distance_to(a.position)
			r = o
	if r == null or posmod(hash([a.id, r.id, roundi(w.los_y * 10.0), a.jam_serial]), 100) >= chance * 100.0:
		return {}
	var t: float = a.jam_ticks / Tick.HZ if a.jam_ticks > 0 else T.JAM_WINDUP
	var to: Vector2 = r.position + r.velocity * t - a.position
	return {"dir": to.normalized() if to.length() > 0.3 else Vector2.ZERO, "sprint": false,
		"block": a.jam_ticks > 0 or rd <= T.JAM_REACH + T.JAM_BOT_LEAD}

## Bot receiver `r`: answer a windup within a yard of reach with a dash along `dir` (his route),
## JAM_BOT_REACT into it, on `chance` of windups (hashed). True when he started the release.
## Called from the bot's think(), which runs once per tick before World.step, on the host only.
static func release(w, r, chance: float, dir: Vector2) -> bool:
	if chance <= 0.0 or r.move_charge < 1.0:
		return false
	var react := windup_ticks() - roundi(T.JAM_BOT_REACT * Tick.HZ)
	for d in w.athletes:
		if d.jam_ticks <= 0 or d.jam_ticks > react or d.team == r.team \
				or d.position.distance_to(r.position) > T.JAM_REACH + 1.0:
			continue
		if posmod(hash([r.id, d.id, roundi(w.los_y * 10.0), r.jam_serial]), 100) < chance * 100.0:
			return w.evade(r.id, false, dir)
	return false
