extends RefCounted
## A replayed view's clip (player.gd): the recorded celebration and the get-up before it (#561), the
## dive / lying / fair-catch flags, a jump or a throw, else running by its recorded motion, pushing
## while the recording has it engaged in a block (#374, #198). All on the replay's clock.

const Replay := preload("res://src/sim/replay.gd")
const T := preload("res://src/sim/tuning.gd")
const CelebrationPose := preload("res://src/game/art/celebration_pose.gd")

var cheer := {}    # his touchdown celebration, as Replay.active_moves() ({}: none)
var rise := -1.0   # s into his recorded get-up before a celebration (#561), or -1

## move: his entry in Replay.active_moves() ({}: none).
func set_move(move: Dictionary) -> void:
	cheer = move if move.get("name") == "celebrate" else {}
	rise = move["t"] if move.get("name") == "get_up" else -1.0

func choose(v, spd: float) -> void:
	if not cheer.is_empty():
		var clip := CelebrationPose.clip(cheer["kind"], CelebrationPose.DURATION - cheer["t"])
		v._play(clip)
		_seek_looped(v, clip, CelebrationPose.clip_at(cheer["kind"], cheer["t"]))
		return
	if rise >= 0.0:   # down at the touchdown: he gets up as live did (#561)
		v._play("u2/LayToIdle", 0.15, v.RISE_RATE)
		_seek_looped(v, "u2/LayToIdle", rise * v.RISE_RATE)
		return
	if v.line_pose.play(v, INF) or v.replay_dive_pose.play(v):
		return
	if v.replay_flags & Replay.F_DIVING:
		v._play(v.DIVE_CLIP, 0.08, v.DIVE_RATE)
		v._seek_clip(v.DIVE_CLIP, minf(v.replay_down.x * v.DIVE_RATE, v.DIVE_HOLD))
	elif v.replay_flags & Replay.F_GROUNDED:
		if v.replay_down.y > 0.0:
			v._lie_prone(T.DIVE_RECOVER - v.replay_down.x, spd)
		else:
			v._play("u2/Slide", 0.12)
	elif v.jump_pose.play(v):
		pass   # the recorded jump (#380)
	elif v._release_t > 0.0:
		v._play_throw(v.get_process_delta_time())   # on the replay's clock: held while paused, slowed in slow motion (#558)
	elif v.fair_catch_shown and v._waving_fair_catch(spd):
		v._play("Pistol_Aim_Up", 0.12)
	else:
		v._push = (v.replay_flags & Replay.F_PUSH) != 0   # recorded with the sim speed: replay rate can't change it
		# Driven back while pushing: backpedal, as live (facing isn't recorded; the view keeps its own).
		var back: Vector3 = Vector3(-sin(v.rotation.y), 0.0, -cos(v.rotation.y))
		v._locomotion(spd, false, v._push and v._vel.dot(back) < 0.0)

## Hold clip `name` `at` s in: a looping one wraps, a one-shot holds its last frame.
static func _seek_looped(v, name: String, at: float) -> void:
	if v.anim and v.anim.has_animation(name):
		var clip: Animation = v.anim.get_animation(name)
		v._seek_clip(name, minf(at, clip.length) if clip.loop_mode == Animation.LOOP_NONE else fmod(at, clip.length))
