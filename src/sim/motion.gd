extends RefCounted
## Pre-snap motion (#555). A custom play may send one receiver in motion (Playbook "motion"):
## the first snap (Space, or a bot offense's snap) starts him jogging his drawn path at
## MOTION_SPEED, and the ball is snapped when he has run the play's cue ("snap", a share of the
## path). Another snap press while he moves snaps at once. Calls and Flip play are locked while
## he moves (World.motion_t >= 0). Flip play mirrors the path and moves it to the other WR.
## #348: on any other play the QB may send one receiver in motion himself (send(), the "motion"
## action). Then there's no cue: he stops when his path ends and the QB snaps.
## Pure: World.snap() calls start(), World.step() calls step() before the snap.

const T := preload("res://src/sim/tuning.gd")
const Playbook := preload("res://src/sim/playbook.gd")

## The play's motion ({} = none; never on kicks or in Chaosball).
static func of(w) -> Dictionary:
	return w.custom_play.get("motion", {}) if w.kick_play.is_empty() and not w.is_chaos() else {}

## The man in motion, or null.
static func man(w):
	var m := of(w)
	return null if m.is_empty() else w.athlete_at_slot(w.offense_team, Playbook.flip_slot(m["slot"], w.run_flipped))

## His path in field points from `from` (where he stands, or his spot on the line for route art).
static func path(w, from: Vector2) -> Array:
	var out := [from]
	for p in of(w)["path"]:
		var q: Vector2 = from + Vector2(-p.x if w.run_flipped else p.x, p.y)
		out.append(Vector2(clampf(q.x, 0.5, w.field.width - 0.5), q.y))
	return out

static func length(pts: Array) -> float:
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i - 1].distance_to(pts[i])
	return total

## Where the snap catches him, as an offset from his spot: the play motion `m`'s cue along its
## path. His route starts there (route offsets are from it; editor and diagram, #555).
static func cue_offset(m: Dictionary) -> Vector2:
	var pts := [Vector2.ZERO] + Array(m["path"])
	return point_at(pts, length(pts) * float(m["snap"]))

## Where the snap catches him: the play's cue along `pts`.
static func cue_point(w, pts: Array) -> Vector2:
	return point_at(pts, length(pts) * float(of(w)["snap"]))

static func point_at(pts: Array, s: float) -> Vector2:
	for i in range(1, pts.size()):
		var seg: float = pts[i - 1].distance_to(pts[i])
		if s <= seg:
			return pts[i - 1].lerp(pts[i], s / seg) if seg > 0.0 else pts[i]
		s -= seg
	return pts[-1]

## A snap on a motion play that hasn't moved yet starts the motion instead (true).
static func start(w) -> bool:
	var a = man(w)
	if a == null or w.motion_t >= 0.0:
		return false
	w.motion_t = 0.0
	w.motion_id = a.id
	w.motion_pts = path(w, a.position)
	w.event.emit("motion", {"by": a.id})
	return true

## The QB `by` may send a man in motion now (#348): his pre-snap call on a Classic down once his
## huddle has broken, nobody moving yet, and a play with no drawn motion of its own.
static func can_send(w, by) -> bool:
	return w.can_choose_formation(by) and w.motion_t < 0.0 and of(w).is_empty() and w.huddle != w.Huddle.IN

## #348: the QB sends receiver `id` (-1 = the first in receivers_in_order) in motion across the
## formation. Legal by construction: one man, a step straight back to MOTION_DEPTH off the ball
## (behind the line, in front of the QB), then along it to the mirror of his spot (a man near the
## ball goes MOTION_OUT to the outside). Never toward the line, and the neutral zone still holds.
static func send(w, by, id: int) -> bool:
	var recv: Array = w.receivers_in_order()
	var a = w.get_athlete(id) if id >= 0 else (recv[0] if not recv.is_empty() else null)
	if not can_send(w, by) or a == null or not recv.has(a):
		return false
	if w.huddle == w.Huddle.BREAK:
		w.Huddle.line_up(w, w.offense_team)   # still jogging out: set first, as a snap would
	var p: Vector2 = a.position
	var bx: float = w.ball.position.x
	var y := minf(p.y, w.los_y - T.MOTION_DEPTH)
	var x := 2.0 * bx - p.x if absf(p.x - bx) > T.MOTION_OUT / 2.0 else p.x + T.MOTION_OUT
	w.motion_t = 0.0
	w.motion_id = a.id
	w.motion_pts = [p, Vector2(p.x, y), Vector2(clampf(x, 0.5, w.field.width - 0.5), y)]
	w.event.emit("motion", {"by": a.id, "qb": by.id})
	return true

## HUD hint for offense athlete `ath` (sim text: Controls.fill names the keys), or "" (#348).
## `first`: a hint that wins when there is one (the overlay passes #91's clock plays).
static func prompt(w, ath, first := "") -> String:
	if first != "":
		return first
	if w.motion_t >= 0.0 and w.phase == w.Phase.PRESNAP and ath != null and ath.team == w.offense_team:
		return "IN MOTION  ·  {snap} SNAP" if ath.role == ath.Role.QB else "IN MOTION"
	return "{motion} MOTION" if can_send(w, ath) else ""

## Move him along his path; snap on the play's cue.
static func step(w, dt: float) -> void:
	if w.motion_t < 0.0 or w.phase != w.Phase.PRESNAP:
		return
	var a = w.get_athlete(w.motion_id)
	if a == null or w.motion_pts.is_empty():
		return   # (a client knows only that he moves: the host moves him)
	w.motion_t += dt
	var total := length(w.motion_pts)
	var s := minf(w.motion_t * T.MOTION_SPEED, total)
	var at := point_at(w.motion_pts, s)
	var dir: Vector2 = (point_at(w.motion_pts, minf(s + 0.1, total)) - at).normalized()
	var m := of(w)   # a drawn motion snaps on its cue; the QB's own (#348) waits for his snap
	a.velocity = dir * T.MOTION_SPEED if s < total else Vector2.ZERO
	if dir != Vector2.ZERO:
		a.facing = dir
	elif m.is_empty():
		a.facing = Vector2(0, 1)   # #348: his motion is over; he sets, facing upfield
	a.position = at
	w.enforce_neutral_zone(a)   # whatever the path, never into the neutral zone (#348)
	if not m.is_empty() and s >= total * float(m["snap"]) - 0.001:
		w.snap()
