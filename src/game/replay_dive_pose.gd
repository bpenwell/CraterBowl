extends RefCounted
## Reconstruct the live Roll-to-prone blend at a recorded time, including paused seeks.

const Replay := preload("res://src/sim/replay.gd")

var _age := -1.0

func play(view) -> bool:
	var age: float = view.replay_down.x
	var landing: bool = (view.replay_flags & Replay.F_GROUNDED) != 0 \
		and view.replay_down.y > 0.0 and age < view.PRONE_BLEND
	var anim: AnimationPlayer = view.anim
	if anim == null:
		return false
	if not landing:
		if _age >= 0.0 and view._cur == view.PRONE_CLIP:
			anim.play(view.PRONE_CLIP, 0.0)
		_age = -1.0
		return false
	var has_blend: bool = _age >= 0.0 and view._cur == view.PRONE_CLIP
	if has_blend and is_equal_approx(_age, age):
		return true
	var elapsed := age - _age
	if not has_blend or elapsed < 0.0:
		if not anim.has_animation(view.DIVE_CLIP) or not anim.has_animation(view.PRONE_CLIP):
			return false
		anim.play(view.DIVE_CLIP, 0.0)
		anim.seek(view.DIVE_HOLD, true)
		anim.play(view.PRONE_CLIP, view.PRONE_BLEND, 0.0)
		anim.seek(view.PRONE_AT, true)
		elapsed = age
	_age = age
	anim.speed_scale = 1.0
	anim.advance(elapsed)
	anim.advance(0.0)  # Apply both clips with the blend weights from the advanced time.
	anim.speed_scale = 0.0
	view._cur = view.PRONE_CLIP
	return true
