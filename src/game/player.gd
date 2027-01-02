extends Node3D
## View of one sim athlete with two uniforms driven by the Quaternius rig.
## The local team wears the CC0 mannequin and Innerscene helmet. Opponents
## wear a custom Blender uniform, including its own helmet and facemask.
## Mirrors sim state; owns no rules. Cosmetics are view-only.
##
## Animation is chosen from how the node actually moves (works for live sim,
## network interpolation and replays alike) plus a few sim flags.

const T := preload("res://src/sim/tuning.gd")
const Tick := preload("res://src/sim/tick.gd")
const Cos := preload("res://src/sim/cosmetics.gd")
const CharacterArt := preload("res://src/game/art/character_art.gd")
const Emotes := preload("res://src/sim/emotes.gd")
const Dress := preload("res://src/game/art/athlete_dress.gd")   # uniform, gear, numbers, look, labels
const Look := preload("res://src/game/athlete_look.gd")   # head look and catch reach (#245, #246)
const LiveAnim := preload("res://src/game/live_anim.gd")   # the live clip (replay_anim.gd: replayed)
const ThrowPose := preload("res://src/game/throw_pose.gd")   # the pass release (#467)
const ProneLift := preload("res://src/game/prone_lift.gd")   # the lying clip clears the turf (#587)
const Pose := preload("res://src/game/art/athlete_pose.gd")
const StumblePose := preload("res://src/game/art/stumble_pose.gd")
const StumbleRagdoll := preload("res://src/game/art/stumble_ragdoll.gd")
const Ball := preload("res://src/sim/ball.gd")
const TackleFall := preload("res://src/game/art/tackle_fall.gd")
const Replay := preload("res://src/sim/replay.gd")
const LinePose := preload("res://src/game/line_pose.gd")
## A view that moves more than this (yards) in one tick teleported (new play, replay
## seek, swap): snap instead of gliding across the field.
const TELEPORT_DIST := 2.0
## View turn rate (1/s): each tick the drawn facing goes 1 - exp(-TURN_K * DT) of the way to the
## sim's, so a 180 deg cut turns over ~0.2 s instead of in one frame (#423). The sim turns at once.
const TURN_K := 16.0
const TURN_K_THROW := 45.0   # a thrower squares up to the target faster (#467): ~95% of a turn in 0.07 s

## Role -> [width, height] build. Linemen are wide, skill players lean.
const BUILDS := {"OL": [1.2, 1.0], "DL": [1.18, 1.0], "C": [1.18, 0.99], "LB": [1.08, 1.0],
	"QB": [1.0, 1.02], "RB": [1.03, 0.97], "WR": [0.94, 1.03], "CB": [0.94, 1.0], "S": [0.97, 1.0]}
const ROLE_NAMES := ["QB", "C", "WR", "RB", "LB", "CB", "S", "OL", "DL"]
const LINEMEN := ["OL", "DL", "C"]
const MODEL_SCALE := 1.08
const BLEND := 0.18
## Carry pose blend rate (1/s): about 0.2 s to tuck the ball in or out.
const CARRY_K := 14.0
const KICK_TIME := 0.5   # s of the kick swing (athlete_pose.gd KICK_CURVE), from the kick event (#424)
const DASH_LEAN := deg_to_rad(22.0)   # body pitch forward at the middle of a dash
## Head-first dive (#387), UAL clips only. DIVE_CLIP's launch is airborne, belly-down, arms
## ahead (from 0.38 s it tucks into a somersault, so DIVE_RATE ends the 0.35 s dive at ~0.31 s).
## Lying after it: PRONE_CLIP frozen at PRONE_AT (belly-down, arms forward), lifted so its lowest
## bone sits on the turf (prone_lift.gd), PRONE_BLEND to fall there from the launch. With
## GETUP_AT s of recovery left he pushes up through GETUP_CLIP. Not LayToIdle: it starts face-up.
const DIVE_CLIP := "Roll"
const RISE_RATE := 1.6   # u2/LayToIdle when he gets up to celebrate (#426)
const DIVE_RATE := 0.9
const DIVE_HOLD := 0.31   # s into DIVE_CLIP: the launch holds here if the dive lasts longer (slow-motion replay, #460)
const PRONE_CLIP := "Swim_Fwd"
const PRONE_AT := 0.5
const PRONE_BLEND := 0.25
const GETUP_CLIP := "Crouch_Idle"
const GETUP_AT := 0.5
const GETUP_MAX_SPEED := 2.0   # yd/s: no push-up while still sliding faster than this
const GETUP_LATEST := 0.25     # s of recovery left: push up now, sliding or not
const CelebrationPose := preload("res://src/game/art/celebration_pose.gd")
const HOP_CLIP := CelebrationPose.HOP_CLIP
const CATCH_HEIGHT := Look.CATCH_HEIGHT   # tests and replay fixtures read these off the view
const LOOK_VIEW_SIZE := Look.LOOK_VIEW_SIZE
## An engaged block pushes (athlete_pose.gd: the Push clip's upper body over the leg clip)
## only below this speed (yd/s, the jog/sprint split): a blocker and defender moving faster
## than this together run with their arms pumping instead of sprinting with both hands out.
const PUSH_MAX_SPEED := 5.0
## Push clip playback rate (the block's shove cycle).
const PUSH_RATE := 1.3
## Ball seat in hand_r bone space: in the palm, long axis along the forearm (#244).
const BALL_SOCKET := Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3(-0.13, 0.08, 0.0))

var athlete  # sim athlete
var color := Color(0.9, 0.75, 0.2)
var pants_color := Color(0.15, 0.15, 0.2)
var world = null           # optional: sim world (stances)

# Public cosmetics
var body: Node3D           # model root; celebrations spin/flip it
var number_front: Label3D
var number_back: Label3D
var number_text := ""
var trim_color := Color.WHITE
var look := {}
var celebrate_kind := "none"
var celebrate_t := 0.0
var emote_id := ""
var emote_t := 0.0
var kick_t := -1.0   # s into the kick swing; < 0: not kicking
var _celebrate_up := false   # a scorer down at the whistle has got up in the view (#426)
var _phase := -1             # world.phase at the last sync, to see a new play start
var spin_vis_t := 0.0      # view-side spin animation (works for net + local)
var spin_vis_side := 0
var jump_pose := preload("res://src/game/jump_pose.gd").new()   # view-side jump (#379)
var line_pose := LinePose.new()   # Line Play clips: grab, chop, hurdle, flip, pancake, shed (#522)
var bubble: Label3D
var fair_catch_label: Label3D   # "FAIR CATCH" over a signaling returner (#189), built on first use
var fair_catch_shown := false

var model: Node3D
var mesh_i: MeshInstance3D
var anim: AnimationPlayer
var hand_r: Node3D
var pose: Node              # athlete_pose.gd (null without a rig)
var stumble: Node           # stumble_pose.gd, the layer after pose (#389; null without a rig)
var stumble_rag             # stumble_ragdoll.gd: loose upper body on high quality (#390)
var ball_node: Node3D       # the ball while this athlete carries it (presentation.gd sets it)
var look_node: Node3D       # the ball view: heads track it (#245; main.gd sets it)
var _look_point := Vector3.ZERO   # smoothed world-space look target
var _look_decide_t := 0.0         # time to the next look decision
var _look_wanted := false         # last decision: near the camera and watches the ball
var _catch_wanted := false        # last decision: a pass is coming down near this athlete
var exchange_point := Vector3.INF # #556: world point the hands reach for in a handoff/pitch (ball_exchange.gd); INF = none
## Replay flags (replay.gd F_* bits: dive, lying, block, catch, fair catch) while a replay drives this view
## (main._render_replay), else -1 (sync() resets it). A replay moves the view along recorded
## positions; the live athlete's state (a block still engaged at the whistle, lying on the
## turf, a celebration) is not what's on screen, so it must not pick clips or arm poses.
var replay_flags := -1
var replay_evasion := Vector2.ZERO
var replay_jump := 0.0   # the replayed jump's time left (s, #380)
var replay_landed := Vector2(INF, 0.0)   # and landing, as Replay.sample()["landed"]
var replay_down := Vector2.ZERO          # his dive or time on the turf, as Replay.sample()["down"]
var replay_dive_pose := preload("res://src/game/replay_dive_pose.gd").new()
var replay_vel := Vector3.ZERO           # his recorded velocity (view space): the replay speed can't change it (#562)
var replay_anim := preload("res://src/game/replay_anim.gd").new()   # his clip, and the celebration it shows (#561)
var replay_falling := false             # a replay shows his recorded fall (art/replay_fall.gd), as is_falling() live
var snap_carry := false                  # a replay seek: the ball arm takes its pose at once, not eased in (#561)
var replay_rate := 1.0                   # clip speed (Replay.view_rate; 1 when live)
var replay_held := false                 # the replay is paused or at its end: a new clip shows at once
var _skel: Skeleton3D
var _ball_xf := Transform3D()   # palm socket (world), cached at each skeleton update
var _ball_xf_ok := false
var trim_mat: StandardMaterial3D
var is_opponent := false

var _open_gear: Node3D
var _open_helmet: MeshInstance3D
var _opponent_mesh: MeshInstance3D
var _skin_color: Color

var _last_pos := Vector3.ZERO
var _vel := Vector3.ZERO
var _role := ""
var _hit_t := 0.0
var fall    # tackle_fall.gd, built on the first tackle
var _shadow: MeshInstance3D
var chase_sim := false   # up after a tackle away from the sim spot: jogging back to it (interpolate)
## Catch-up speed over the sim's own (yd/s) for chase_sim.
const CHASE_SPEED := 4.0
var _shadow_moved := false   # following a fallen body instead of sitting under the root
var _release_t := 0.0
var _throw_aim := false   # the throw being released has a target to face (#467)
var _throw_yaw := 0.0
var _cur := ""
var _was_down := false
var _dove := false       # this time down started with a dive: lie prone, push up (#387)
## The live _dove while a replay drives this view (#569). ponytail: online the host plays on under
## the replay, so a new knockdown there keeps the old value; fix needs a "down from a dive" sim bit.
var _live_dove := false
var _prone_lift := 0.0   # m: prone_lift.gd's PRONE_LIFT or more while the prone hold plays, then eases off
var _ground_bones: Array[int] = []   # hand_l, hand_r, Head: kept on the turf while prone
var _push := false   # this frame: an engaged block at a pushing pace (see _choose_anim)
# Render interpolation (docs/optimization/README.md): sync()/place() record the last two
# sim poses once per physics tick; interpolate(f) draws between them every frame.
var _prev_pos := Vector3.ZERO
var _cur_pos := Vector3.ZERO
var _prev_yaw := 0.0
var _cur_yaw := 0.0
var _want_yaw := 0.0   # sim facing sync() last aimed at; place() turns _cur_yaw toward it (TURN_K)
var _has_pose := false

func setup(a, c: Color, w = null, opponent := false) -> void:
	athlete = a
	color = c
	world = w
	is_opponent = opponent
	pants_color = Color(0.16, 0.17, 0.22) if a.team == 0 else Color(0.92, 0.92, 0.94)

func _ready() -> void:
	body = Node3D.new()
	body.name = "Body"
	add_child(body)
	model = CharacterArt.instance()
	model.rotation.y = PI          # glTF faces +Z; our forward is -Z
	model.scale = Vector3.ONE * MODEL_SCALE
	body.add_child(model)
	mesh_i = CharacterArt.find_mesh(model)
	anim = CharacterArt.find_anim(model)
	var skel: Skeleton3D = mesh_i.get_parent() if mesh_i else null
	var chest := Dress.uniform(self, skel)   # skin, uniform colors, trim, the chest/Head/hand_r attachments, helmet
	_skel = skel
	_look_decide_t = float(athlete.id % 6) / Tick.HZ   # stagger: the 14 views don't all decide on the same frame
	if skel:
		pose = Pose.new()
		pose.push_clip = anim.get_animation("Push") if anim and anim.has_animation("Push") else null
		skel.add_child(pose)
		stumble = StumblePose.new()
		skel.add_child(stumble)   # after pose: modifiers run in child order
		skel.add_child(preload("res://src/game/art/hand_floor.gd").new(self))   # last: no hands in the turf (#457)
		stumble_rag = StumbleRagdoll.new(self)
		# Ground clearance and the ball socket both use the pose that will be drawn.
		skel.skeleton_updated.connect(_on_skeleton_updated)
	Dress.gear(self, chest)   # pads, opponent uniform, numbers, blob shadow
	apply_look(Cos.DEFAULT_LOOK.merged({"number": (athlete.id % 90) + 10}, true))
	_last_pos = Vector3(athlete.position.x, 0, -athlete.position.y)
	_play("Idle", 0.0)
	if anim:
		anim.seek(randf() * 1.5, true)
	sync()

func set_opponent(opponent: bool) -> void:   # athlete_dress.gd
	Dress.set_opponent(self, opponent)

## Apply a (sanitized) look. Purely visual (athlete_dress.gd).
func apply_look(lk: Dictionary) -> void:
	Dress.apply_look(self, lk)

## The kick event: swing the right leg through the ball (#424).
func kick_swing() -> void:
	kick_t = 0.0

func celebrate(kind: String) -> void:
	if kind != "none":
		celebrate_kind = kind
		celebrate_t = CelebrationPose.DURATION

## Taunt: plays the clip (when not running) and a speech bubble overhead.
func emote(id: String) -> void:
	if not Emotes.has(id):
		return
	emote_id = id
	emote_t = Emotes.DURATION
	if bubble == null:
		bubble = Dress.taunt_bubble(self)
	bubble.text = Emotes.bubble(id)
	bubble.visible = true

## Moon Hop height (yd) t s into the 1.5 s celebration: three whole hops, so it ends on the
## turf (sin(6t) left him 0.37 m up at the end, then dropped him in one frame, #468).
static func hop_lift(t: float) -> float:
	return CelebrationPose.hop_lift(t)

func is_celebrating() -> bool:   # what's on screen, live or replayed
	if replay_flags >= 0:
		return not replay_anim.cheer.is_empty()
	return celebrate_t > 0.0 and not _down()   # down: the ball stays in his hands until he is up

## Diving, lying on the turf or in a tackle fall (live views), and not yet up to celebrate.
## Live: down at his touchdown, so he gets up (u2/LayToIdle at RISE_RATE) before he celebrates (#426).
func rising() -> bool:
	return celebrate_t > 0.0 and _down() and not is_falling()

func _down() -> bool:
	return (athlete.is_diving() or athlete.is_grounded() or is_falling()) and not _celebrate_up

## Tackle impact reaction.
func hit() -> void:
	_hit_t = 0.6

## Tackled while carrying: go down hugging the ball (tackle_fall.gd). run = this athlete's
## velocity, contact = the velocity the hit drives the contact point to (yd/s, world),
## contact_h = the hit's height (yd). fumble: the ball came out, so he scrambles up sooner.
func tackled(run: Vector3, impulse: Vector3, point: Vector3, fumble := false) -> void:
	kick_t = -1.0   # the fall captures the body as it is: not mid-swing
	if pose == null or _skel == null:
		hit()
		return
	if fall == null:
		fall = TackleFall.new(self)
	fall.start(run, impulse, point, fumble)

func is_falling() -> bool:
	return fall != null and fall.active

## Where this athlete is on the ground: under the body while he's down (ring, blob shadow).
func ground_position() -> Vector3:
	return fall.ground_position() if is_falling() else Vector3(global_position.x, 0.0, global_position.z)

## Follow-through after the ball leaves the hand, facing `target` (throw_pose.gd).
func throw_release(target = null) -> void:
	ThrowPose.release(self, target)

func _aiming_throw() -> bool:
	return _release_t > 0.0 and _throw_aim

## Where the ball sits when this athlete carries it (world space).
func hand_position() -> Vector3:
	return hand_r.global_position if hand_r and hand_r.is_inside_tree() else global_position + Vector3(0, 1.1, 0)

## Carry the ball (`ball` = the ball view) or stop (null). two_hand: passer holding before the throw.
func set_carry(ball: Node3D, two_hand := false) -> void:
	ball_node = ball
	if pose:
		pose.two_hand = two_hand

## The held ball's world transform: seated in the right palm (unit scale), as of the
## last skeleton update. Godot 4.3 applies the pose modifier only during that update;
## read the bones at any other time and you get the plain clip pose.
func ball_transform() -> Transform3D:
	if _ball_xf_ok:
		return _ball_xf
	return Transform3D(global_basis.orthonormalized(), hand_position() - global_basis.z.normalized() * 0.15)

## The held ball in skeleton space: between both hands for a passer's hold, else the right palm.
func ball_local(sk: Skeleton3D) -> Transform3D:
	var held = pose.hold_ball(sk) if pose else null
	var at: Transform3D = held if held != null else sk.get_bone_global_pose(sk.find_bone("hand_r")) * BALL_SOCKET
	var hug = pose.secure_ball(sk) if pose else null
	return at.interpolate_with(hug, pose.secure) if hug != null else at

## A pass (not the snap) is in the air.
func _pass_in_air() -> bool:
	return int(world.ball.state) == Ball.State.IN_FLIGHT and not world.snap_in_flight()

func _on_skeleton_updated() -> void:
	if not is_inside_tree():
		return
	ProneLift.raise(self)
	_pin_ball()

func _pin_ball() -> void:
	var held := ball_node != null and is_instance_valid(ball_node)
	if not held and exchange_point == Vector3.INF:
		return   # only the carrier (or a hand in a handoff, #556) pays for this (per-frame work is change-driven)
	var xf := _skel.global_transform * ball_local(_skel)
	_ball_xf = Transform3D(xf.basis.orthonormalized(), xf.origin)
	_ball_xf_ok = true
	if held:
		ball_node.global_transform = _ball_xf

func _show_role_build(role: int) -> void:
	var name_for_role: String = ROLE_NAMES[role] if role >= 0 and role < ROLE_NAMES.size() else "WR"
	if name_for_role != _role:
		_role = name_for_role
		var build: Array = BUILDS.get(name_for_role, [1.0, 1.0])
		scale = Vector3(build[0], build[1], (build[0] + 1.0) * 0.5)

## Mirror the sim position/facing. Animation runs in _process.
func sync() -> void:
	var back := replay_flags >= 0   # the replay just closed: take the live pose at once (#569)
	if back:
		_release_t = 0.0   # a replayed throw or jump ends with the replay
		jump_pose.reset()
		_dove = _live_dove
	replay_flags = -1
	# Not moving: keep the last wanted facing. Reading back the drawn rotation (itself
	# interpolated from the targets) fed the view's own facing into the next target and shook it (#422).
	var yaw := _want_yaw if _has_pose else rotation.y
	var to_foe := _to_foe()
	# The snap's tick and a jump to a new spot take the sim's facing at once: a snap from the
	# huddle lines everyone up and snaps in one tick, so a player standing still would keep (or
	# slowly turn from) facing the huddle's middle. Without a huddle it is the facing he had.
	var jumped: bool = (world != null and int(world.phase) == 1 and _phase == 0) \
		or (_has_pose and Vector3(athlete.position.x, 0, -athlete.position.y).distance_to(_cur_pos) > TELEPORT_DIST)
	var turn_now := false
	if athlete.blocking:
		yaw = atan2(-athlete.facing.x, athlete.facing.y)
	elif _aiming_throw():
		yaw = _throw_yaw   # the throw: face the target, even on the run
	elif _push and to_foe != Vector2.ZERO:
		yaw = atan2(-to_foe.x, to_foe.y)   # a block faces its opponent, even while driven back
	elif athlete.speed() > 0.1:
		yaw = atan2(-athlete.velocity.x, athlete.velocity.y)
	elif athlete.facing.length() > 0.1 and world != null and (int(world.phase) == 0 or jumped):
		yaw = atan2(-athlete.facing.x, athlete.facing.y)
		turn_now = jumped and int(world.phase) != 0
	_want_yaw = yaw
	var p := Vector3(athlete.position.x, 0, -athlete.position.y)
	if back:
		_hand_over(p, Vector3(athlete.velocity.x, 0, -athlete.velocity.y))
	place(p, yaw, not turn_now)
	_show_role_build(athlete.role)
	if celebrate_t > 0.0 and not _down():   # down in the end zone: he gets up, then celebrates (#426)
		celebrate_t = maxf(0.0, celebrate_t - Tick.DT)
	var phase: int = int(world.phase) if world != null else -1
	if phase != _phase:
		_phase = phase
		if phase == 0:   # a new play lines up: no dead-ball taunt or celebration carries into it (#426)
			emote_t = 0.0
			celebrate_t = 0.0
			_celebrate_up = false

## The replay's clip speed (#562). Only looping clips run backward: a one-shot would stop at its start.
func _clip_rate(name: String) -> float:
	if replay_flags < 0:
		return 1.0
	return replay_rate if replay_rate >= 0.0 or anim.get_animation(name).loop_mode != Animation.LOOP_NONE else 0.0

## `at` >= 0: start the clip there.
func _play(name: String, blend: float = BLEND, speed: float = 1.0, at: float = -1.0) -> void:
	if anim == null or not anim.has_animation(name):
		return
	anim.speed_scale = speed * (stumble.anim_scale() if stumble else 1.0) * _clip_rate(name)
	if _cur != name:
		_cur = name
		anim.play(name, 0.0 if replay_flags >= 0 and replay_held else blend)   # a held replay can't run a cross-fade
		if at >= 0.0:
			anim.seek(at, true)

func _process(delta: float) -> void:
	if delta <= 0.0 or body == null:
		return
	var v := (position - _last_pos) / delta
	_last_pos = position
	if v.length() > 30.0:   # teleport (new play / replay seek)
		v = Vector3.ZERO
	_vel = _vel.lerp(v, clampf(delta * 12.0, 0.0, 1.0)) if replay_flags < 0 else replay_vel
	var spd := Vector2(_vel.x, _vel.z).length()
	var live := replay_flags < 0
	var diving: bool = athlete.is_diving() if live else (replay_flags & Replay.F_DIVING) != 0
	var down: bool = diving or (athlete.is_grounded() or is_falling() if live else (replay_flags & Replay.F_GROUNDED) != 0)
	# Live views turn in place() (smoothed per tick); a replay (no recorded facing, #209) or a
	# view jogging back after a fall (interpolate() leaves it alone) faces the way it moves.
	if spd > 0.4 and not down and not ((live and athlete.blocking) or _push) and (chase_sim or (not live and not _aiming_throw())):
		rotation.y = lerp_angle(rotation.y, atan2(-_vel.x, -_vel.z), clampf(delta * 14.0, 0.0, 1.0))
	_hit_t = maxf(0.0, _hit_t - delta)
	emote_t = maxf(0.0, emote_t - delta)
	if kick_t >= 0.0:
		kick_t = kick_t + delta * replay_rate if kick_t + delta * replay_rate < KICK_TIME else -1.0   # a replay's clock (#477)
	if pose:
		pose.kick_phase = kick_t / KICK_TIME if kick_t >= 0.0 else -1.0
	if bubble:
		bubble.visible = emote_t > 0.0 and live   # a live taunt isn't in the replay (#569)
		bubble.modulate.a = clampf(emote_t / 0.3, 0.0, 1.0)
	# Menu/POTG stub athletes have no spin state.
	if live and athlete.has_method("is_spinning") and athlete.is_spinning() and spin_vis_t <= 0.0:
		spin_vis_t = T.SPIN_TIME
		spin_vis_side = athlete.spin_dir
	spin_vis_t = maxf(0.0, spin_vis_t - delta)
	if live:
		jump_pose.update(athlete, delta)
	else:
		jump_pose.show_replay(replay_jump, replay_landed)
	line_pose.update(athlete, world, replay_flags, jump_pose.vis_t > 0.0, delta)
	if live:   # a replay sets it from the recording (place_replay)
		_release_t = maxf(0.0, _release_t - delta)
	var fc: bool = (live and world != null and world.get("fair_catch_id") == athlete.id and int(world.phase) == 1) \
		or (not live and (replay_flags & Replay.F_FAIR_CATCH) != 0)
	if fc != fair_catch_shown:
		Dress.show_fair_catch(self, fc)
	if stumble:
		stumble.follow(athlete, replay_flags, delta)
		stumble.free_r = 1.0 - maxf(pose.weight, pose.catch_weight)   # the ball arm stays tucked
		stumble.free_l = 1.0 - maxf(pose.weight if pose.two_hand else 0.0, pose.catch_weight)
		stumble_rag.update(delta)
	_push = false
	if live:
		_choose_anim(spd, down)
	else:
		_choose_replay_anim(spd)
	_was_down = down
	if live and not down:
		_dove = false
	if pose:
		var target := 1.0 if ball_node != null else 0.0
		if not live and _release_t > 0.0 and ball_node == null:
			pose.weight = 0.0   # as in throw_release: the throw clip plays untouched
		var k := 1.0 if snap_carry else 1.0 - exp(-CARRY_K * delta)
		snap_carry = false
		pose.weight = lerpf(pose.weight, target, k)
		if absf(pose.weight - target) < 0.01:
			pose.weight = target
		pose.push_weight = lerpf(pose.push_weight, 1.0 if _push else 0.0, 1.0 - exp(-CARRY_K * delta))
		if pose.push_weight < 0.01 and not _push:
			pose.push_weight = 0.0
		if not is_falling():   # tackle_fall.gd owns the hug while he goes down
			# In the air with the ball, both hands secure it: the Jump loop held the free arm out (#425).
			var hug := 1.0 if ball_node != null and jump_pose.vis_t > 0.0 else 0.0
			pose.secure = lerpf(pose.secure, hug, k)
			if pose.secure < 0.01 and hug == 0.0:
				pose.secure = 0.0
		if pose.push_clip and pose.push_weight > 0.0:
			pose.push_time = fposmod(pose.push_time + delta * PUSH_RATE * (1.0 if live else replay_rate), pose.push_clip.length)
		Look.update(self, delta, down, diving)
	# Celebration flourishes on top of the dance.
	body.rotation = Vector3.ZERO
	if _cur == DIVE_CLIP and anim.current_animation_position > DIVE_HOLD and not line_pose.rolling():
		anim.seek(DIVE_HOLD)   # past it the clip tucks into a somersault
	# Raise the body as soon as the pose needs clearance. Ease it down when the cross-fade ends.
	ProneLift.update(self, delta)   # a held replay frame snaps
	body.position = Vector3(0.0, jump_pose.lift() + _prone_lift, 0.0)
	if live and athlete.is_spinning():
		body.rotation.y = TAU * (1.0 - athlete.move_t / T.SPIN_TIME)
	else:
		var dash_left: float = athlete.move_t if live else replay_evasion.y
		if dash_left > 0.0 and not (athlete.is_grounded() if live else down) and not is_falling():
			body.rotation.x = -DASH_LEAN * sin(PI * (1.0 - dash_left / T.DASH_TIME))
	line_pose.apply_body(body)
	if is_celebrating():   # live off celebrate_t, replayed off the replay's clock (#561)
		CelebrationPose.apply(body, celebrate_kind if live else replay_anim.cheer["kind"], celebrate_t if live else CelebrationPose.DURATION - replay_anim.cheer["t"])
	elif (live and spin_vis_t > 0.0) or (not live and replay_evasion.x != 0.0):
		# Spin move: one full turn toward the spin side (left = counter-clockwise from above).
		var spin_left := spin_vis_t if live else absf(replay_evasion.x)
		var side := float(spin_vis_side) if live else signf(replay_evasion.x)
		body.rotation.y = -side * TAU * ease(1.0 - spin_left / T.SPIN_TIME, -1.6)
	if is_falling():
		fall.update(delta)
	if _shadow and (_shadow_moved or is_falling()):
		_shadow_moved = is_falling()
		_shadow.global_position = ground_position() + Vector3(0, 0.02, 0) if _shadow_moved else global_position + Vector3(0, 0.02, 0)

func _choose_anim(spd: float, down: bool) -> void:   # live_anim.gd
	LiveAnim.choose(self, spd)

## Clearance can rise immediately. A lower requirement eases in to avoid a drop at the end of the fade.
static func settle_prone_lift(current: float, required: float, delta: float) -> float:
	return maxf(required, lerpf(current, required, 1.0 - exp(-CARRY_K * delta)))

## spd: how fast the body still slides; the push-up waits until it has nearly stopped, or
## GETUP_LATEST s are left.
func _lie_prone(recover_left: float, spd: float) -> void:
	if recover_left > GETUP_AT or (spd > GETUP_MAX_SPEED and recover_left > GETUP_LATEST):
		_play(PRONE_CLIP, PRONE_BLEND, 1.0, PRONE_AT)
		anim.seek(PRONE_AT)   # held here; speed_scale 0 would also freeze the cross-fade into it
	else:
		_play(GETUP_CLIP, 0.3)

func _choose_replay_anim(spd: float) -> void:   # replay_anim.gd
	replay_anim.choose(self, spd)

## The sim direction (unit) to the athlete this one is engaged with, or zero.
func _to_foe() -> Vector2:
	var foe = world.get_athlete(athlete.engaged_with) if world != null and athlete.engaged_with >= 0 else null
	return (foe.position - athlete.position).normalized() if foe != null else Vector2.ZERO

## A replay frame drives this view (replay_anim.gd place). smp: Replay.sample(), where this athlete is `i`.
func place_replay(p: Vector3, flags: int, smp := {}, i := 0) -> void:
	replay_anim.place(self, p, flags, smp, i)

## Live <-> replay: the next clip, spot and speed start fresh, with no cross-fade, slide or
## jog carried over from the other side (#569). vel: the new side's speed (view axes).
func _hand_over(p: Vector3, vel: Vector3) -> void:
	if anim:
		anim.stop()   # the next _play starts its clip without a blend from this one
		_cur = ""
	_has_pose = false   # place() snaps and clears the post-tackle chase
	_last_pos = p
	_vel = vel
	_was_down = false   # live: pick the down clip again
	_prone_lift = 0.0

## Record a new sim (or replay) pose, once per physics tick. Big jumps snap.
## smooth: turn toward `yaw` at TURN_K. A replay passes false: it has no recorded facing and
## hands in the view's own turned rotation (main._render_replay).
func place(p: Vector3, yaw: float, smooth := true) -> void:
	if not _has_pose or p.distance_to(_cur_pos) > TELEPORT_DIST:
		if is_falling():
			fall.stop()   # next play: back on his feet
		chase_sim = false
		_prev_pos = p
		_prev_yaw = yaw
		_has_pose = true
	else:
		_prev_pos = _cur_pos
		_prev_yaw = _cur_yaw
		if smooth:
			yaw = lerp_angle(_cur_yaw, yaw, 1.0 - exp(-(TURN_K_THROW if _aiming_throw() else TURN_K) * Tick.DT))
	_cur_pos = p
	_cur_yaw = yaw
	if is_falling() or chase_sim:
		return   # the fallen body owns where it lies (moving the node would drag the physics bones)
	position = p
	rotation.y = yaw

## Per render frame (main._render_frame, before this node's _process):
## f = Engine.get_physics_interpolation_fraction() in [0, 1].
func interpolate(f: float) -> void:
	if is_falling():
		return
	if chase_sim:
		# Back on his feet where he fell: run to where the sim has him, a bit faster than the
		# sim moves. _process turns him to face the way he goes and picks the run clip from it.
		var to := _prev_pos.lerp(_cur_pos, f)
		var spd := _prev_pos.distance_to(_cur_pos) * Tick.HZ + CHASE_SPEED
		position = position.move_toward(to, spd * get_process_delta_time())
		chase_sim = position.distance_to(to) > 0.01
		if not chase_sim:   # back on the spot: turn from the jog to the sim facing (place()), no snap
			_prev_yaw = rotation.y
			_cur_yaw = rotation.y
		return
	position = _prev_pos.lerp(_cur_pos, f)
	rotation.y = lerp_angle(_prev_yaw, _cur_yaw, f)

## Latest sim (or replay) pose this view is heading to; `position` may lag it by < 1 tick.
func target_position() -> Vector3:
	return _cur_pos
