extends RefCounted
## The pass release for player.gd: the throw clip's follow-through, THROW_TIME s from THROW_FROM of
## the clip at THROW_RATE, facing the target (#467). Live from the throw event, replayed from the
## recorded move (replay_anim.gd, #558). Static: the throw timer stays on the view (`_release_t`,
## `_throw_aim`, `_throw_yaw`). Moved out of player.gd (#405).

const THROW_CLIP := "u2/OverhandThrow"
const THROW_TIME := 0.55   # s the release plays, from THROW_FROM of the clip, at THROW_RATE
const THROW_FROM := 0.42
const THROW_RATE := 1.4

## Follow-through after the ball leaves the hand (player.gd throw_release).
## target: where the pass goes (field plane), so he faces it as he throws (#467).
static func release(v, target) -> void:
	if v.replay_flags >= 0:
		return   # thrown live while this view shows a replay
	start(v, 0.0, target - v.athlete.position if target is Vector2 and v.athlete != null else Vector2.ZERO)
	v.set_carry(null)
	if v.pose:
		v.pose.weight = 0.0   # the throw clip plays untouched from its first frame
	play(v)

## `t` s into a throw (live: 0; replays: from the recording) along `dir` (field plane).
static func start(v, t: float, dir: Vector2) -> void:
	v._release_t = maxf(0.0, THROW_TIME - t)
	v._throw_aim = dir.length() > 0.1
	if v._throw_aim:
		v._throw_yaw = atan2(-dir.x, dir.y)

## The release clip, at the point `_release_t` says. ahead: s the clip still advances this frame
## after the seek, for a replay that seeks every frame (else a paused throw shows a frame late).
static func play(v, ahead := 0.0) -> void:
	v._play(THROW_CLIP, 0.1, THROW_RATE)
	var anim = v.anim
	if anim and anim.has_animation(THROW_CLIP):
		anim.seek(anim.get_animation(THROW_CLIP).length * THROW_FROM + (THROW_TIME - v._release_t) * THROW_RATE
			- ahead * anim.speed_scale, true)
