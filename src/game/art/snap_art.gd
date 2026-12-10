extends RefCounted
## View-only snap. Start from the center's last drawn palm and remove that offset as
## the drawn ball advances toward the QB. Clients can receive the snap event before
## their interpolated ball reaches takeoff, so the event only arms the effect.

const Athlete := preload("res://src/sim/athlete.gd")
const Ball := preload("res://src/sim/ball.gd")
const T := preload("res://src/sim/tuning.gd")

const FOLLOW_THROUGH := 0.27   # fraction of the flight at the peak of the arm swing
const SNAP_GRACE := 0.25      # s for the snapshot interpolation delay

var _world
var _center
var _qb: Athlete
var _spot := Vector3.ZERO
var _offset := Vector3.ZERO
var _remaining := 0.0

func start(w, views: Array, qb_id: int, remote: bool) -> void:
	stop()
	if w.kick_play == "kickoff" or (not remote and not w.snap_in_flight()):
		return
	var qb: Athlete = w.get_athlete(qb_id)
	if qb == null or qb.role != Athlete.Role.QB:
		return
	var c: Athlete = w.find_role(qb.team, Athlete.Role.C)
	if c == null or c.id >= views.size():
		return
	_world = w
	_center = views[c.id]
	_qb = qb
	_spot = Vector3(c.position.x, T.BALL_CARRY_HEIGHT, -c.position.y)
	_offset = _center.ball_transform().origin - _center.global_position - Vector3.UP * T.BALL_CARRY_HEIGHT
	_remaining = T.SNAP_TIME + SNAP_GRACE

## True while placing a flying snap, including while a joiner's latest snapshot
## says the QB has it but their interpolated ball is still travelling to him.
func update(delta: float, w, ball_view: Node3D, replaying: bool) -> bool:
	if _qb == null:
		return false
	_remaining -= delta
	if replaying or w != _world or _remaining <= 0.0 or w.kick_play == "kickoff" or not is_instance_valid(_center):
		stop()
		return false
	if w.phase == w.Phase.PRESNAP and w.ball.is_held_by(_center.athlete.id):
		return false   # the reliable event arrived before the first live snapshot
	var still_snapping: bool = (w.ball.state == Ball.State.IN_FLIGHT and w.ball.velocity.is_zero_approx()) \
		or w.ball.is_held_by(_qb.id)
	if not still_snapping or w.phase != w.Phase.LIVE:
		stop()
		return false
	var at := ball_view.global_position
	var to_qb := Vector3(_qb.position.x - _spot.x, 0.0, -_qb.position.y - _spot.z)
	var progress := clampf((at - _spot).dot(to_qb) / maxf(to_qb.length_squared(), 0.001), 0.0, 1.0)
	if w.ball.is_held_by(_qb.id) and progress >= 0.99:
		stop()
		return false
	ball_view.global_position = flight_point(at, _offset, progress)
	if _center.pose != null:
		_center.pose.hike_weight = hike_weight(progress)
	return true

static func flight_point(sim: Vector3, hand_offset: Vector3, progress: float) -> Vector3:
	return sim + hand_offset * (1.0 - smoothstep(0.0, 1.0, progress))

static func hike_weight(progress: float) -> float:
	return smoothstep(0.0, FOLLOW_THROUGH, progress) * (1.0 - smoothstep(FOLLOW_THROUGH, 1.0, progress))

func stop() -> void:
	if is_instance_valid(_center) and _center.pose != null:
		_center.pose.hike_weight = 0.0
	_world = null
	_center = null
	_qb = null
