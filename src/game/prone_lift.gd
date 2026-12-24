extends RefCounted
## Prone clearance for player.gd (#387, #587): while the lying clip (PRONE_CLIP) plays, the body
## rides at least PRONE_LIFT up and high enough that the lowest hand or head stays PRONE_TURF over
## the turf. The skeleton update raises it at once for the pose that will be drawn; the render step
## eases it down when the cross-fade ends. Static: the lift (`_prone_lift`) stays on the view.
## Moved out of player.gd (#405).

const PRONE_LIFT := 0.27
const PRONE_TURF := 0.05   # m: the lowest hand or head stays this far up (bone centres, not skin)

## Per render frame, before the body is placed: the lift the clip needs now, eased down from the
## last one (player.gd settle_prone_lift). A held replay frame snaps.
static func update(v, delta: float) -> void:
	var prone: bool = v._cur == v.PRONE_CLIP and not v.is_falling()
	var required_lift := maxf(PRONE_LIFT, under_turf(v)) if prone else 0.0
	v._prone_lift = required_lift if v.replay_flags >= 0 and v.replay_held else v.settle_prone_lift(v._prone_lift, required_lift, delta)

## After each skeleton update: raise the body at once if the drawn pose dips under the turf.
static func raise(v) -> void:
	if v._cur == v.PRONE_CLIP and not v.is_falling():
		var lift := under_turf(v)
		if lift > v._prone_lift:
			v.body.position.y += lift - v._prone_lift
			v._prone_lift = lift

## How far (m) the clip's lowest hand or head sits under the turf, without the prone lift.
## The render step eases the lift from the prior pose. The skeleton update clears the final pose.
static func under_turf(v) -> float:
	var skel = v._skel
	if skel == null:
		return 0.0
	if v._ground_bones.is_empty():
		for b in ["hand_l", "hand_r", "Head"]:
			v._ground_bones.append(skel.find_bone(b))
	var low := INF
	for b in v._ground_bones:
		if b >= 0:
			low = minf(low, (skel.global_transform * skel.get_bone_global_pose(b).origin).y)
	return 0.0 if low == INF else v._prone_lift + PRONE_TURF - (low - v.global_position.y)
