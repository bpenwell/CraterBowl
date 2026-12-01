extends RefCounted
## Pre-snap motion (#555). A custom play may send one receiver in motion (Playbook "motion"):
## the first snap (Space, or a bot offense's snap) starts him jogging his drawn path at
## MOTION_SPEED, and the ball is snapped when he has run the play's cue ("snap", a share of the
## path). Another snap press while he moves snaps at once. Calls and Flip play are locked while
## he moves (World.motion_t >= 0). Flip play mirrors the path and moves it to the other WR.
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
	w.motion_pts = path(w, a.position)
	w.event.emit("motion", {"by": a.id})
	return true

## Move him along his path; snap on the play's cue.
static func step(w, dt: float) -> void:
	if w.motion_t < 0.0 or w.phase != w.Phase.PRESNAP:
		return
	var a = man(w)
	if a == null or w.motion_pts.is_empty():
		return   # (a client knows only that he moves: the host moves him)
	w.motion_t += dt
	var total := length(w.motion_pts)
	var s := minf(w.motion_t * T.MOTION_SPEED, total)
	var at := point_at(w.motion_pts, s)
	var dir: Vector2 = (point_at(w.motion_pts, minf(s + 0.1, total)) - at).normalized()
	a.velocity = dir * T.MOTION_SPEED if s < total else Vector2.ZERO
	if dir != Vector2.ZERO:
		a.facing = dir
	a.position = at
	if s >= total * float(of(w)["snap"]) - 0.001:
		w.snap()
