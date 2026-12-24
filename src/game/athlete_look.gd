extends RefCounted
## Heads track the ball (#245) and hands get ready for a pass, then reach for it (#246), or go to
## a handoff's exchange point (#556): player.gd's look and catch weights on its athlete_pose.gd
## modifier. Static: the look state stays on the view, where the tests read it. Moved out of
## player.gd (#405); replay_bits.gd records the catch window with the same rules.

const Ball := preload("res://src/sim/ball.gd")
const Replay := preload("res://src/sim/replay.gd")
## Head look smoothing (1/s): the look point trails a fast ball a little, like eyes do.
const LOOK_K := 10.0
## Heads only turn when the athlete is big enough on screen to see it: the camera view's
## half-height (yd) at the athlete's distance must be under this. About 25 yd away for the
## 65 deg follow camera, further for zoomed replay cameras. Saves the look math (#245).
const LOOK_VIEW_SIZE := 16.0
## Offensive players only watch a pass or loose ball this close (yd).
const WATCH_RANGE := 15.0
## "Near the camera" and "watches the ball" rarely change frame to frame: decide them this
## often (staggered by athlete id) instead of every frame (#245, LOG.md perf-08).
const LOOK_DECIDE_HZ := 10.0
## Catch pose (#246): athletes who watch a pass and are this close (yd) to where it comes
## down through chest height get ready to catch it.
const CATCH_RANGE := 6.0
const CATCH_HEIGHT := 1.4   # yd: about chest height
## They raise their hands only for the last CATCH_LEAD s of the flight (ball distance / ball
## speed). Without it, everyone near the landing spot ran with hands up for the whole flight,
## a second or more on a deep pass. The weight blend (CARRY_K) is ~99% in by the catch.
const CATCH_LEAD := 0.45
## Hands go from the ready stance to the ball as it closes from REACH_FAR to REACH_NEAR (yd).
## The sim catches inside a 1.2 yd ground radius, which puts the ball about 2 yd from the
## chest at the catch (game_flow A04): REACH_NEAR is that, so the arms are fully out as it snaps in.
const REACH_FAR := 4.5
const REACH_NEAR := 2.0

## True when an athlete `dist` yd from a camera with vertical FOV `fov_deg` is close
## enough on screen for a head turn to be seen.
static func head_visible(dist: float, fov_deg: float) -> bool:
	return dist * tan(deg_to_rad(fov_deg) * 0.5) < LOOK_VIEW_SIZE

## Does an athlete watch the ball right now (#245)? Nobody engaged in a block. The defense
## reads it: the snap, the carrier, a pass. Offensive linemen only on a loose ball near them.
## Other offensive players watch for the snap, then only a pass or loose ball near them
## (they're running routes or blocking while it's held).
static func watches_ball(offense: bool, lineman: bool, engaged: bool, presnap: bool, ball_state: int, dist: float) -> bool:
	if engaged:
		return false
	if not offense:
		return true
	var near := dist < WATCH_RANGE
	if ball_state == Ball.State.LOOSE:
		return near
	return not lineman and (presnap or (ball_state == Ball.State.IN_FLIGHT and near))

## View v's athlete, right now (see watches_ball).
static func watches_now(v) -> bool:
	if v.world == null or v.look_node == null:
		return false
	return watches_ball(v.athlete.team == v.world.offense_team, v._role in v.LINEMEN, v.athlete.engaged_with >= 0 or v.athlete.blocking,
		int(v.world.phase) == 0, int(v.world.ball.state), v.global_position.distance_to(v.look_node.global_position))

## Heads track the ball (not the carrier's own; not while down, celebrating, too far from
## the camera to see, or when the athlete has no reason to watch it).
static func update(v, delta: float, down: bool, diving: bool) -> void:
	var pose = v.pose
	v._look_decide_t -= delta
	if v._look_decide_t <= 0.0:
		v._look_decide_t = 1.0 / LOOK_DECIDE_HZ
		var cam: Camera3D = v.get_viewport().get_camera_3d()
		v._look_wanted = cam != null and head_visible(v.global_position.distance_to(cam.global_position), cam.fov) and watches_now(v)
		v._catch_wanted = v._look_wanted and _near_catch_point(v)
	var watching: bool = v._look_wanted and v.look_node != null and v.ball_node == null and not v.is_celebrating()
	var looking := watching and not down
	var k := 1.0 - exp(-LOOK_K * delta)
	if v.look_node != null and (looking or pose.look_weight > 0.0):   # also while fading out, so a fading head never points at an old spot
		var target: Vector3 = v.look_node.global_position
		# Snap after a teleport (new spot, replay seek) so every head doesn't sweep the field.
		var snap: bool = pose.look_weight <= 0.0 or target.distance_to(v._look_point) > v.TELEPORT_DIST * 2.0
		v._look_point = target if snap else v._look_point.lerp(target, k)
		pose.look_target = v._skel.global_transform.affine_inverse() * v._look_point
	pose.look_weight = lerpf(pose.look_weight, 1.0 if looking else 0.0, k)
	if pose.look_weight < 0.01 and not looking:
		pose.look_weight = 0.0
	# A Classic receiver can catch while diving. The arms reach over the existing slide.
	var dive_reach: bool = watching and diving and not v.athlete.is_grounded() \
		and v.world != null and not v.world.is_chaos() and not v.world.kicked
	_update_catch(v, delta, looking or dive_reach, dive_reach)

## Where a pass in flight comes down through height h (field x, y), on its way down. A
## pass that never climbs to h (a low line drive) uses where it lands. Same flight math as
## presentation.gd's landing marker.
static func catch_point(pos: Vector3, vel: Vector3, g: float, h: float) -> Vector2:
	var disc := vel.z * vel.z + 2.0 * g * (pos.z - h)
	if disc < 0.0:
		h = 0.0
		disc = vel.z * vel.z + 2.0 * g * pos.z
	var t := (vel.z + sqrt(maxf(disc, 0.0))) / g if g > 0.0 else 0.0
	return Vector2(pos.x, pos.y) + Vector2(vel.x, vel.y) * maxf(t, 0.0)

static func _near_catch_point(v) -> bool:
	var b = v.world.ball
	if not v._pass_in_air():
		return false
	var cp := catch_point(b.position, b.velocity, v.world.gravity(), CATCH_HEIGHT)
	return v.athlete.position.distance_to(cp) < CATCH_RANGE

## Catch pose (#246): ready stance as the pass comes in, hands to the ball as it closes.
static func _update_catch(v, delta: float, can_reach: bool, dive_reach: bool) -> void:
	var pose = v.pose
	var chest: Vector3 = v.global_position + Vector3.UP * (CATCH_HEIGHT + v.jump_pose.lift())   # in a jump the chest rides up (#361)
	var exchanging: bool = v.exchange_point != Vector3.INF   # a handoff or pitch (#556): the hands go to its point
	var catching: bool = exchanging or ((v.replay_flags & (Replay.F_CATCH | Replay.F_REACH)) != 0 and v.look_node != null if v.replay_flags >= 0 \
		else v.world != null and v.look_node != null and v._pass_in_air() and (v.athlete.reaching or (v._catch_wanted and can_reach \
		and v.look_node.global_position.distance_to(chest) < CATCH_LEAD * v.world.ball.velocity.length())))
	if catching:
		# Diving (#360): the reach frame and twist follow the dive. Fresh catch: no blend in.
		var dive := 1.0 if not exchanging and (dive_reach if v.replay_flags < 0 else (v.replay_flags & Replay.F_DIVING) != 0) else 0.0
		pose.catch_dive = dive if pose.catch_weight <= 0.0 else lerpf(pose.catch_dive, dive, 1.0 - exp(-v.CARRY_K * delta))
		var ball: Vector3 = v.exchange_point if exchanging else v.look_node.global_position
		pose.catch_target = v._skel.global_transform.affine_inverse() * ball
		pose.catch_reach = 1.0 if not exchanging and (v.athlete.reaching if v.replay_flags < 0 else v.replay_flags & Replay.F_REACH != 0) else clampf((REACH_FAR - ball.distance_to(chest)) / (REACH_FAR - REACH_NEAR), 0.0, 1.0)
	elif pose.catch_weight <= 0.0:
		return
	pose.catch_weight = lerpf(pose.catch_weight, 1.0 if catching else 0.0, 1.0 - exp(-v.CARRY_K * delta))
	if pose.catch_weight < 0.01 and not catching:
		pose.catch_weight = 0.0
