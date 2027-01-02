extends RefCounted
## A replayed view (player.gd): the recorded frame it shows (place), and its clip (choose): the
## recorded celebration and the get-up before it (#561), the dive / lying / fair-catch flags, a jump
## or a throw, else running by its recorded motion, pushing while the recording has it engaged in a
## block (#374, #198), and still before the snap in the live stance (#570). All on the replay's clock.

const Replay := preload("res://src/sim/replay.gd")
const T := preload("res://src/sim/tuning.gd")
const CelebrationPose := preload("res://src/game/art/celebration_pose.gd")
const LiveAnim := preload("res://src/game/live_anim.gd")
const ThrowPose := preload("res://src/game/throw_pose.gd")

var cheer := {}    # his touchdown celebration, as Replay.active_moves() ({}: none)
var rise := -1.0   # s into his recorded get-up before a celebration (#561), or -1
var stance := false   # the frame shows the pre-snap stance (Replay.sample()["stance"], #570)

## move: his entry in Replay.active_moves() ({}: none).
func set_move(move: Dictionary) -> void:
	cheer = move if move.get("name") == "celebrate" else {}
	rise = move["t"] if move.get("name") == "get_up" else -1.0

## Replay frame for view v (player.gd place_replay). The first one takes over from the live body
## even on a short rewind. smp: Replay.sample(), where this athlete is `i`. Without it he stands
## still, with no jump or throw.
func place(v, p: Vector3, flags: int, smp: Dictionary, i: int) -> void:
	if v.replay_flags < 0:
		if v.is_falling():
			v.fall.stop()
		v._live_dove = v._dove   # sync() gives it back: a live diver still pushes up after the replay
		v._dove = false
		v._hand_over(p, Vector3.ZERO)
	v.replay_flags = flags
	var athlete = v.athlete
	if athlete != null:
		var offense: int = smp.get("offense", -1)
		var role: int = athlete.role
		if offense >= 0:
			role = athlete.off_role if athlete.team == offense else athlete.def_role
		v._show_role_build(role)
	var recorded: bool = not smp.is_empty()
	v.replay_jump = smp["jump"][i] if recorded else 0.0
	v.replay_landed = smp["landed"][i] if recorded else Vector2(INF, 0.0)
	v.replay_down = smp["down"][i] if recorded else Vector2.ZERO
	v.replay_vel = Vector3(smp["vel"][i].x, 0.0, -smp["vel"][i].y) if recorded else Vector3.ZERO
	var evasions = smp.get("evasions")
	v.replay_evasion = evasions.get(i, Vector2.ZERO) if evasions != null else Vector2.ZERO
	stance = smp.get("stance", false)
	var move: Dictionary = smp["moves"].get(i, {}) if recorded else {}
	set_move(move)
	v._release_t = 0.0
	if move.get("name") == "throw":
		ThrowPose.start(v, move["t"], move["dir"])
	v.kick_t = move["t"] if move.get("name") == "kick" and move["t"] < v.KICK_TIME else -1.0   # the recorded swing (#477)
	v.place(p, v._throw_yaw if v._aiming_throw() else v.rotation.y)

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
		_seek_clip(v, v.DIVE_CLIP, minf(v.replay_down.x * v.DIVE_RATE, v.DIVE_HOLD))
	elif v.replay_flags & Replay.F_GROUNDED:
		if v.replay_down.y > 0.0:
			v._lie_prone(T.DIVE_RECOVER - v.replay_down.x, spd)
		else:
			v._play("u2/Slide", 0.12)
	elif v.jump_pose.play(v):
		pass   # the recorded jump (#380)
	elif v._release_t > 0.0:
		ThrowPose.play(v, v.get_process_delta_time())   # on the replay's clock: held while paused, slowed in slow motion (#558)
	elif v.fair_catch_shown and LiveAnim.waving_fair_catch(v, spd):
		v._play("Pistol_Aim_Up", 0.12)
	else:
		v._push = (v.replay_flags & Replay.F_PUSH) != 0   # recorded with the sim speed: replay rate can't change it
		# Driven back while pushing: backpedal, as live (facing isn't recorded; the view keeps its own).
		var back: Vector3 = Vector3(-sin(v.rotation.y), 0.0, -cos(v.rotation.y))
		# ponytail: set_lock isn't recorded (the flags float is full). Bots never break stance, so a still
		# LB/CB/S counts as set; one a human stood up to roam crouches when he stops. Record break_stance as a move if that shows.
		LiveAnim.locomotion(v, spd, stance, v._push and v._vel.dot(back) < 0.0, true)

## Hold clip `name` `at` s in: a looping one wraps, a one-shot holds its last frame.
static func _seek_looped(v, name: String, at: float) -> void:
	if v.anim and v.anim.has_animation(name):
		var clip: Animation = v.anim.get_animation(name)
		_seek_clip(v, name, minf(at, clip.length) if clip.loop_mode == Animation.LOOP_NONE else fmod(at, clip.length))

## Hold a replayed one-shot at `at` s. The clip still advances this frame after the seek.
static func _seek_clip(v, name: String, at: float) -> void:
	if v.anim and v.anim.has_animation(name):
		v.anim.seek(at - v.get_process_delta_time() * v.anim.speed_scale, true)
