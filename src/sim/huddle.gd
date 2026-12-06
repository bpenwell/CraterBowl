extends RefCounted
## Huddles (classic scrimmage downs in a real match: Match.huddles). After the whistle each team
## gathers in a ring on its own side of the ball (the ball waits on its spot) while its call is
## picked. A call breaks that team's huddle and its players jog to their spots (World.lineup):
## the offense on a play call (protocol.gd: play, cplay, Repeat last, a kick call; bots after
## AI_HUDDLE_TIME), the defense on a defensive call. A bot defense also breaks when the offense
## does (it lines up as the offense comes out) or after AI_HUDDLE_TIME; a defense a human calls
## (World.defense_picks, #542) keeps its huddle until its call, at most DEF_HUDDLE_TIME after the
## offense broke, and a snap waits for it (World.snap). Otherwise a snap lines up anyone still on
## the way first, so the snapped state is exactly the one a down without huddles starts from. Pure.

const T := preload("res://src/sim/tuning.gd")
enum { NONE, IN, BREAK }

static func state(w, team: int) -> int:
	return w.huddle if team == w.offense_team else w.def_huddle

static func _set_state(w, team: int, s: int) -> void:
	if team == w.offense_team:
		w.huddle = s
	else:
		w.def_huddle = s

## Both teams: remember each athlete's spot (and facing) on the line, then stand each team in a
## ring HUDDLE_DEPTH off the ball on its own side, facing its middle.
static func gather(w) -> void:
	w.lineup = {}
	w.huddle_t = {}
	for team in 2:
		var side := -1.0 if team == w.offense_team else 1.0
		var members: Array = w.athletes.filter(func(a): return a.team == team)
		var center := Vector2(w.field.width * 0.5, w.los_y + side * T.HUDDLE_DEPTH)
		var radius := 1.1 + 0.15 * members.size()
		for i in members.size():
			var a = members[i]
			w.lineup[a.id] = [a.position, a.facing]
			var ang := -side * PI * 0.5 + TAU * float(i) / members.size()   # slot 0 nearest the ball
			a.position = center + Vector2(cos(ang), sin(ang)) * radius
			a.velocity = Vector2.ZERO
			a.facing = (center - a.position).normalized()
		_set_state(w, team, IN)
	w._sync_ball()

## Break `team`'s huddle: its players jog to the line (step()).
static func break_up(w, team: int) -> void:
	if state(w, team) == IN:
		_set_state(w, team, BREAK)
		w.huddle_t[team] = 0.0

static func step(w, dt: float) -> void:
	if w.def_huddle == IN and w.huddle != IN:   # the offense is out: a human defense's call clock runs
		w.huddle_t["wait"] = w.huddle_t.get("wait", 0.0) + dt
		if w.huddle_t["wait"] >= T.DEF_HUDDLE_TIME:
			break_up(w, 1 - w.offense_team)
	for team in 2:
		if state(w, team) != BREAK:
			continue
		w.huddle_t[team] = w.huddle_t.get(team, 0.0) + dt
		var done := true
		for id in w.lineup.keys():
			var a = w.get_athlete(id)
			if a.team != team:
				continue
			var to: Vector2 = w.lineup[id][0] - a.position
			var d := to.length()
			if d <= T.HUDDLE_JOG_SPEED * dt or w.huddle_t[team] >= T.HUDDLE_BREAK_MAX:
				a.position = w.lineup[id][0]   # there (or out of time: bodies in the way)
				a.velocity = Vector2.ZERO
				a.facing = w.lineup[id][1]
			else:
				a.velocity = to / d * T.HUDDLE_JOG_SPEED
				a.position += a.velocity * dt
				a.facing = to / d
				done = false
		if done:
			_finish(w, team)

## Everyone to his spot at once (the snap, or a new down set up while still huddled).
static func line_up_now(w) -> void:
	for team in 2:
		line_up(w, team)

## `team` to its spots at once (#348: the QB's motion call sets his offense first).
static func line_up(w, team: int) -> void:
	for id in w.lineup:
		var a = w.get_athlete(id)
		if a.team == team:
			a.position = w.lineup[id][0]
			a.velocity = Vector2.ZERO
			a.facing = w.lineup[id][1]
	_finish(w, team)

static func _finish(w, team: int) -> void:
	_set_state(w, team, NONE)
	for id in w.lineup.keys():
		if w.get_athlete(id).team == team:
			w.lineup.erase(id)
	w._sync_ball()
