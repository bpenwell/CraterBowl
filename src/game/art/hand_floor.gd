extends SkeletonModifier3D
## Keeps the hands out of the turf through the LayToIdle get-up (#457). The clip itself plants
## each palm with the wrist about 0.03 m up, but whatever blends into it does not: the 0.15 s
## cross-fade from Slide (a knockdown that isn't a tackle) and tackle_fall.gd's Hold (the lying
## pose fading into the clip, joint by joint) swing a hand through the ground, up to 0.09 m deep.
## A hand under HAND_FLOOR swings its whole arm up about the shoulder, in the vertical plane, just
## far enough: the elbow and hand keep their shape, the body and feet don't move.
## The same floor clears the wrists when the tackled carrier settles hugging the ball (#487), and
## during that held-ball tackle the wrists first follow the hug socket if the football hits the turf (#611).
## Runs last: tackle_fall.gd keeps it after the physical bones and the get-up Hold.
## View-only; no bone work outside the get-up or held-ball tackle.

const CLIP := "u2/LayToIdle"
## m: the lowest a wrist bone centre may sit (the clip's own planted palm, at the smallest scale).
const HAND_FLOOR := 0.025
const ARMS := [["upperarm_l", "hand_l"], ["upperarm_r", "hand_r"]]

var view   # player.gd
var _bones := []   # [upperarm, hand] bone ids

func _init(v) -> void:
	view = v
	name = "HandFloor"   # tackle_fall.gd keeps it after its Hold

static func needs_clearance(clip: String, holding_during_fall: bool) -> bool:
	return clip == CLIP or holding_during_fall

func _process_modification() -> void:
	var holding_during_fall: bool = view.ball_node != null and view.is_falling()
	if not needs_clearance(view._cur, holding_during_fall):
		return
	var sk := get_skeleton()
	if sk == null:
		return
	if holding_during_fall:
		view.pose.clear_secure_grip(sk)
	if _bones.is_empty():
		for a in ARMS:
			_bones.append([sk.find_bone(a[0]), sk.find_bone(a[1])])
	for b in _bones:
		if b[0] >= 0 and b[1] >= 0:
			lift(sk, b[0], b[1], HAND_FLOOR)

## Swings the arm rooted at `upper` up about its shoulder until `hand` (world) is at least
## `min_y` m up. Returns how far (rad) it turned.
static func lift(sk: Skeleton3D, upper: int, hand: int, min_y: float) -> float:
	var g := sk.global_transform
	var arm := sk.get_bone_global_pose(upper)
	var s := g * arm.origin
	var v := g * sk.get_bone_global_pose(hand).origin - s
	var reach := v.length()
	if s.y + v.y >= min_y or reach < 0.001:
		return 0.0
	var axis := v.cross(Vector3.UP)
	if axis.length() < 0.001:   # hand straight under the shoulder: swing it out sideways
		axis = g.basis.z.cross(Vector3.UP)
	var turn := asin(clampf((min_y - s.y) / reach, -1.0, 1.0)) - asin(clampf(v.y / reach, -1.0, 1.0))
	# The same turn in skeleton space (uniform scale and a yaw: the axis just turns with it).
	var local_axis := (g.basis.inverse() * axis).normalized()
	sk.set_bone_global_pose(upper, Transform3D(Basis(local_axis, turn) * arm.basis, arm.origin))
	return turn
