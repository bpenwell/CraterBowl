extends RefCounted
## Bodies meeting in live play: body collisions, tackles and strips (fumbles), stumbles over
## divers and bodies on the turf (#389), and forward progress (#98). The state (_fp_*,
## _impact_rolls) lives on World; this is its rules. Pure (no RNG: fumble rolls hash the play
## situation): World.step calls in.

const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const Field := preload("res://src/sim/field.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Ball := preload("res://src/sim/ball.gd")

static func resolve_collisions(w) -> void:
	var min_d := T.BODY_RADIUS * 2.0
	w._fp_frame_push = 0.0
	var c: Athlete = w.carrier()
	var athletes: Array = w.athletes
	for i in athletes.size():
		var a: Athlete = athletes[i]
		if a.is_grounded():
			continue
		for j in range(i + 1, athletes.size()):
			var o: Athlete = athletes[j]
			if o.is_grounded():
				continue
			var delta: Vector2 = o.position - a.position
			var d := delta.length()
			if d < min_d:
				var n := delta / d if d > 0.0001 else Vector2(1, 0)
				var push := (min_d - d) * 0.5
				a.position -= n * push
				o.position += n * push
				if c and a.team != o.team and (a == c or o == c):
					# Opponent body contact moving the carrier; + = toward his own goal (driven back).
					var moved: float = (-n.y if a == c else n.y) * push
					w._fp_frame_push -= moved * w.attack_sign(c.team)

static func check_tackles(w) -> void:
	var c: Athlete = w.carrier()
	if c == null:
		return
	w.last_possession = c.team
	var field: Field = w.field
	var z := field.zone_of(c.position)
	var scoring_zone := Field.Zone.ENDZONE_B if c.team == w.offense_team else Field.Zone.ENDZONE_A
	if z == scoring_zone:
		w._whistle("touchdown", {"carrier": c.id, "team": c.team, "points": w.streak_points() if w.is_chaos() else 6})
		return
	if z == Field.Zone.OUT_OF_BOUNDS:
		w._whistle("out_of_bounds", {"carrier": c.id, "team": c.team})
		return
	if c.is_grounded():
		# Carrier dove and hit the turf: down where they landed (by = -1: no tackler).
		w._whistle("tackle", {"by": -1, "carrier": c.id, "team": c.team, "dive": true})
		return
	for a in w.athletes:
		if a.team != c.team and a.is_diving() and not c.is_spinning() and a.position.distance_to(c.position) <= T.TACKLE_REACH:
			# A stumbling carrier is tackled, never stripped: stumbles let pursuers catch him from
			# behind, where strips are likeliest, and phase 1 adds no fumbles (#389; off balance is #391).
			if not c.is_stumbling() and _is_strip(w, a, c):
				fumble(w, c, a)
			else:
				w._whistle("tackle", {"by": a.id, "carrier": c.id, "team": c.team})
			return

## Stumbles (#389): a runner crossing a diving or lying opponent loses speed for a moment.
## Runs after check_tackles, so a dive in reach still tackles; this only covers near misses
## and bodies on the turf. Pure function of positions, velocities and stamina (no RNG).
static func check_trips(w) -> void:
	var c: Athlete = w.carrier()
	for r in w.athletes:
		if not r.can_act() or r.is_spinning() or r.is_jumping() or r.trip_immune_t > 0.0 \
				or r.velocity.length() < T.TRIP_MIN_SPEED:
			continue
		var best := 0.0
		var by: Athlete = null
		for o in w.athletes:
			if o.team != r.team and (o.is_diving() or o.is_grounded()):
				var sev := trip_severity(r, o, r == c)
				if sev > best:   # the worst contact wins, whatever the iteration order
					best = sev
					by = o
		var tier := trip_tier(best)
		# A lighter contact late in a stumble never downgrades it (a bobble would give the sprint back).
		if tier != Athlete.Stumble.NONE and not (r.is_stumbling() and tier < r.stumble_tier):
			r.trip(tier)
			w.event.emit("stumble", {"id": r.id, "by": by.id, "tier": tier})

## How hard runner `r` trips on opponent `o` (0 = no contact). A carrier is clipped by a dive
## that just missed (TACKLE_REACH < d <= ANKLE_REACH, no longer closing); anyone trips over a body within
## TRIP_REACH, worst when crossing it square-on. Tired legs trip harder.
static func trip_severity(r: Athlete, o: Athlete, is_carrier: bool) -> float:
	var d := r.position.distance_to(o.position)
	var square := 0.0
	if o.is_diving() and is_carrier:
		# Only a dive that missed: one still closing in may reach TACKLE_REACH next tick and tackle.
		if d <= T.TACKLE_REACH or d > T.ANKLE_REACH or (o.velocity - r.velocity).dot(r.position - o.position) > 0.0:
			return 0.0
		square = T.ANKLE_SQUARE
	elif d <= T.TRIP_REACH:
		var across := absf(r.velocity.normalized().cross(o.facing.normalized()))
		square = lerpf(T.TRIP_SQUARE_ALONG, 1.0, across)
	else:
		return 0.0
	var balance := lerpf(T.TRIP_BALANCE_TIRED, T.TRIP_BALANCE_FRESH, r.stamina)
	return r.velocity.length() / T.SPRINT_SPEED * square * balance

## Severity to tier. TRIP (>= 1.0: falls) is phase 3 (#391); until then it stays a STUMBLE.
static func trip_tier(severity: float) -> int:
	if severity >= T.STUMBLE_SEVERITY:
		return Athlete.Stumble.STUMBLE
	if severity >= T.BOBBLE_SEVERITY:
		return Athlete.Stumble.BOBBLE
	return Athlete.Stumble.NONE

## Forward progress (#98): while an opponent is within CONTACT_REACH of the carrier (plus a short
## grace after contact breaks), track the furthest point he reached and how far opposing bodies
## pushed him back. A carrier who retreats on his own (a QB drifting back with a rusher on him)
## isn't credited; one driven back by contact is.
static func track_progress(w, dt: float) -> void:
	var c: Athlete = w.carrier()
	if c == null:
		w._fp_carrier = -1
		w._fp_open = false
		return
	if c.id != w._fp_carrier:
		w._fp_carrier = c.id
		w._fp_open = false
	var s: float = w.attack_sign(c.team)
	var touching := false
	for a in w.athletes:
		if a.team != c.team and a.position.distance_to(c.position) <= T.CONTACT_REACH:
			touching = true
			break
	var y := s * c.position.y
	if touching and not w._fp_open:
		w._fp_open = true
		w._fp_best = y + maxf(0.0, w._fp_frame_push)   # where he was before this frame's push
		w._fp_pushed = w._fp_frame_push
	elif w._fp_open:
		w._fp_best = maxf(w._fp_best, y)
		w._fp_pushed += w._fp_frame_push
	if touching:
		w._fp_grace = T.FORWARD_PROGRESS_GRACE
	elif w._fp_open:
		w._fp_grace -= dt
		if w._fp_grace <= 0.0:
			w._fp_open = false

## The one sack rule (#911, #664): the offense's QB down behind the line (tackled, or his own dive)
## before any pass or kick. A kneel (#91) isn't one. World._whistle flags the `tackle` event with
## `sack: true` from it, after forward progress has set `dead_ball_spot`; Stats, the replay's
## PlaySummary, the overlay's dead-ball line and the sound cues all read that flag.
static func is_sack(w, c: Athlete, data: Dictionary) -> bool:
	return c.team == w.offense_team and c.role == Athlete.Role.QB and not w.forward_pass_thrown \
		and not w.kicked and not data.has("clock_play") and w.dead_ball_spot.y < w.los_y

## Yards the spot moves forward of the carrier's current position under forward progress (>= 0).
static func forward_progress_credit(w) -> float:
	var c: Athlete = w.carrier()
	if c == null or not w._fp_open or c.id != w._fp_carrier:
		return 0.0
	var y: float = w.attack_sign(c.team) * c.position.y
	return maxf(0.0, minf(w._fp_best, y + maxf(0.0, w._fp_pushed)) - y)

## Fumble chance is a hit-quality outcome: closing speed along the contact normal,
## how far behind the carrier the diver came from, and the carrier's fatigue.
static func _is_strip(w, diver: Athlete, c: Athlete) -> bool:
	var normal := diver.position.direction_to(c.position)
	if normal.is_zero_approx():
		normal = diver.facing
	var impact := maxf(0.0, (diver.velocity - c.velocity).dot(normal))
	# The diver is behind him only if behind both ways he can face: his travel facing and a backpedal,
	# eyes upfield. They agree for a carrier moving upfield or across; one moving back toward his own goal
	# could be either, so neither the rusher he gives ground to nor a diver he runs into hits him from behind (#119).
	var backpedal := Vector2(c.facing.x, absf(c.facing.y) * w.attack_sign(c.team))
	var behind := minf(diver.facing.dot(c.facing), diver.facing.dot(backpedal))
	var risk := fumble_risk(impact, c.stamina, behind, c.last_sprinting)
	return _impact_roll(w, diver.id, c.id) < risk

## Deterministic pseudo-random roll in [0, 1) from the play situation (sim must stay pure).
static func _impact_roll(w, a: int, b: int) -> float:
	w._impact_rolls += 1
	var h := hash([1837, a, b, int(round(w.play_time * Tick.HZ)), w._impact_rolls])
	return float(posmod(h, 100000)) / 100000.0

## 0 when the diver comes from the side or front (facing dot <= FUMBLE_BEHIND_DOT),
## rising to 1 when diver and carrier face the same way (hit squarely from behind).
static func behind_factor(facing_dot: float) -> float:
	return clampf((facing_dot - T.FUMBLE_BEHIND_DOT) / (1.0 - T.FUMBLE_BEHIND_DOT), 0.0, 1.0)

## `impact`: closing speed (yd/s); `facing_dot`: diver.facing . carrier.facing, or less for a retreating carrier (_is_strip);
## `sprinting`: the carrier was sprinting. Fresh carriers can fumble from big hits;
## fatigue multiplies the whole chance.
static func fumble_risk(impact: float, stamina: float, facing_dot: float = -1.0, sprinting: bool = false) -> float:
	var force := clampf(impact / (T.DIVE_SPEED + T.SPRINT_SPEED), 0.0, 1.0)
	var hit := T.FUMBLE_HIT_RISK * force * force
	var rear := behind_factor(facing_dot) * (T.FUMBLE_REAR_SPRINT if sprinting else T.FUMBLE_REAR)
	var fatigue := clampf((T.FUMBLE_FRESH_STAMINA - stamina) / T.FUMBLE_FRESH_STAMINA, 0.0, 1.0)
	var mult := 1.0 + T.FUMBLE_FATIGUE_GAIN * fatigue * fatigue
	return minf(T.FUMBLE_MAX_RISK, (hit + rear) * mult)

static func fumble(w, c: Athlete, by: Athlete) -> void:
	var ball: Ball = w.ball
	ball.state = Ball.State.LOOSE
	ball.holder_id = -1
	ball.position = Vector3(c.position.x, c.position.y, T.BALL_CARRY_HEIGHT)
	var knock := c.velocity * 0.45 + by.facing * 2.4
	ball.velocity = Vector3(knock.x, knock.y, 3.0)
	c.recover_t = T.FUMBLE_KNOCKDOWN
	c.velocity *= 0.3
	w.last_possession = c.team
	w.event.emit("fumble", {"carrier": c.id, "by": by.id, "at": c.position})
