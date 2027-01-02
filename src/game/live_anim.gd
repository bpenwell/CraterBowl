extends RefCounted
## A live view's clip (player.gd), the counterpart of replay_anim.gd: the get-up before a touchdown
## celebration (#426), the celebration, a tackle fall, a dive, a Line Play result, lying on the
## turf, a jump, a hit, a throw, a taunt, the fair-catch wave, a block, else running. Picked from
## the live sim athlete. replay_anim.gd shares the running and fair-catch clips. Moved out of
## player.gd (#405).

const Emotes := preload("res://src/sim/emotes.gd")
const CelebrationPose := preload("res://src/game/art/celebration_pose.gd")

static func choose(v, spd: float) -> void:
	if v.rising():
		# Down at the touchdown: the sim holds a dead ball's holder where he is (world.gd step),
		# so he'd lie there the whole dead ball. Get up now, then celebrate (#426).
		v._play("u2/LayToIdle", 0.15, v.RISE_RATE)
		if v.anim == null or v.anim.current_animation_position < v.anim.current_animation_length - 0.05:
			return
		v._celebrate_up = true
	if v.celebrate_t > 0.0 and not v._down():
		v._play(CelebrationPose.clip(v.celebrate_kind, v.celebrate_t))
		return
	if v.is_falling():
		v._dove = false   # a fumble fall from the dive gets up through tackle_fall.gd, then stands
		if not v.fall.holding() and not v.fall.rising():   # hit-stop: keep the contact frame; getting up: tackle_fall plays it
			v._play("Idle", 0.1)   # under the ragdoll: only the neck and clavicles still follow a clip
		return
	var athlete = v.athlete
	if athlete.is_diving() and not v._celebrate_up:
		v._dove = true
		v._play(v.DIVE_CLIP, 0.08, v.DIVE_RATE)
		return
	if v.line_pose.play(v, athlete.recover_t):
		return
	if athlete.is_grounded() and not v._celebrate_up:
		if v._dove:
			v._lie_prone(athlete.recover_t, spd)   # clients get the real recover_t too (#397)
			return
		# Knocked down (not a dive): lie on the turf, then pop back up as the recovery ends.
		if not v._was_down or v._cur == "u2/Slide_Start":
			v._play("u2/Slide", 0.12)
		if athlete.recover_t < 0.7:
			v._play("u2/LayToIdle", 0.15, 1.6)
		return
	if v.jump_pose.play(v):
		return
	if v._hit_t > 0.0:
		v._play("u2/Hit_Knockback", 0.08, 1.3)
		return
	if v._release_t > 0.0:
		return
	if v.emote_t > 0.0 and spd < 1.5:
		v._play(Emotes.clip(v.emote_id), 0.12)
		return
	if v.fair_catch_shown and waving_fair_catch(v, spd):
		v._play("Pistol_Aim_Up", 0.12)   # arm straight up: the fair-catch wave
		return
	# A little hysteresis on the speed: no flicker at the edge. Holding Grab: hands up and out (#526, was a shield disc).
	v._push = (athlete.engaged_with >= 0 or athlete.blocking) and spd < v.PUSH_MAX_SPEED + (0.5 if v.pose and v.pose.push_weight > 0.5 else 0.0)
	if athlete.blocking and athlete.engaged_with < 0 and spd < 0.5:
		v._play("Crouch_Idle")   # set to take on a rusher (#517: no more Idle_Shield arm, #427)
		return
	var presnap: bool = v.world != null and int(v.world.phase) == 0
	# Driven back while facing the blocker: the jog runs in reverse, a backpedal.
	locomotion(v, spd, presnap, v._push and athlete.velocity.dot(v._to_foe()) < 0.0, athlete.set_lock)

## The label tracks the call through the whistle. Once the hands start going to the
## ball, let the regular catch pose take over from the wave.
static func waving_fair_catch(v, spd: float) -> bool:
	return spd < 1.5 and (v.pose == null or v.pose.catch_weight < 0.05)

## Mid-swing (#424) a kicker stands on his plant foot, live and replayed. presnap: still, a
## lineman crouches in his stance, and so does a LB/CB/S who is `set_lock`ed (in the huddle too).
## A replay passes its recorded phase (#570).
static func locomotion(v, spd: float, presnap: bool, backward: bool, set_lock: bool) -> void:
	if v.kick_t >= 0.0:
		v._play("Idle", 0.05)   # the swing plants him: he comes off his run-up at speed (#477)
		return
	if spd < 0.5:
		if presnap and (v._role in v.LINEMEN or (v._role in ["LB", "CB", "S"] and set_lock)):
			v._play("Crouch_Idle")   # a set LB/CB/S crouches ready, a roamer stands (#427, was Idle_Shield)
		else:
			v._play("Idle")
	elif spd < 5.0:
		v._play("Jog_Fwd", v.BLEND, clampf(spd / 3.6, 0.6, 1.6) * (-1.0 if backward else 1.0))
	else:
		v._play("Sprint", v.BLEND, clampf(spd / 6.8, 0.8, 1.7))
