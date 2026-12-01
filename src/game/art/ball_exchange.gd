extends RefCounted
## Handoff and pitch on screen (#556). View-only: the sim gives the runner the ball at once
## (World.handoff) or flies a pitch like the snap (World.pitch).
## Handoff: for SHOW seconds the QB's and the runner's hands meet between them (player.gd
## exchange_point drives their catch pose) and the ball slides from the QB's palm into the
## runner's, so the QB extends it and the runner takes it. Then the runner tucks it.
## Pitch: the runner reaches for the toss until it is in his hands; the QB's hands follow
## the ball out for the first half of the flight.

const T := preload("res://src/sim/tuning.gd")

const SHOW := 0.3          # s the handoff takes on screen
const MEET_HEIGHT := 1.15  # yd: belly height, a little under the catch chest (player.gd CATCH_HEIGHT)

var from := -1   # the QB's view index, -1 = no exchange on screen
var to := -1     # the runner's
var t := 0.0
var pitch := false

func on_event(n: String, d: Dictionary, views: Array) -> void:
	if n == "pitch" or (n == "handoff" and not d.get("pitch", false)):
		stop(views)
		from = int(d.get("by", -1))
		to = int(d.get("to", -1))
		t = 0.0
		pitch = n == "pitch"

## Per frame, before the ball view is placed. Returns true while it placed the ball itself
## (a handoff on screen: nobody carries it then); false leaves the ball to the caller.
func update(delta: float, w, views: Array, ball_view: Node3D) -> bool:
	if from < 0:
		return false
	var a = views[from] if from < views.size() else null
	var b = views[to] if to >= 0 and to < views.size() else null
	t += delta
	# Only the ball's holder decides, which a client knows from snapshots (a client's world never
	# flies the pitch itself, and the event can land a snapshot before the new holder does).
	var held_on: bool = not w.ball.is_held_by(to) if pitch else w.ball.holder_id in [from, to]
	var on: bool = a != null and b != null and held_on and t < (T.PITCH_TIME + 0.2 if pitch else SHOW)
	if not on:
		stop(views)
		return false
	if pitch:
		b.exchange_point = ball_view.global_position
		a.exchange_point = ball_view.global_position if t < T.PITCH_TIME * 0.5 else Vector3.INF
		return false
	var meet: Vector3 = (a.global_position + b.global_position) * 0.5 + Vector3.UP * MEET_HEIGHT
	a.exchange_point = meet
	b.exchange_point = meet
	ball_view.global_transform = a.ball_transform().interpolate_with(b.ball_transform(), smoothstep(0.0, SHOW, t))
	return true

func stop(views: Array) -> void:
	for i in [from, to]:
		if i >= 0 and i < views.size():
			views[i].exchange_point = Vector3.INF
	from = -1
	to = -1
