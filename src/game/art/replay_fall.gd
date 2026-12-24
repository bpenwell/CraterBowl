extends SkeletonModifier3D
## A tackle fall in replays (#561). Live, it records the pose that was drawn, once per replay frame,
## from contact until he's back on the sim spot. In a replay it puts that pose back for the
## replay's current time, with no physics, so a pause, slow motion, a step or a seek shows the
## right pose. tackle_fall.gd's ragdoll is never run again: it could land differently.
##
## It reads the pose on skeleton_updated, after every modifier and before Godot puts the clip pose
## back. It writes the pose as the last modifier, then the view pins the ball (player.gd _pin_ball).
## A replayed view's root follows the body over the ground, so the ring and shadow do too. One per
## athlete, built for his first fall (components/replay_motion.gd); inactive otherwise.

const FallTrack := preload("res://src/sim/fall_track.gd")
const NEAR := 1.0   # yd

var view          # player.gd
var id := -1      # his index in the replay's frames
var _bones: Array[int] = []
var _replay = null     # recording into this one; null: not recording
var _track := {}       # the fall being recorded, once it has a sample
var _next := 0         # record from this frame on
var _pose := {}        # FallTrack.sample() to show
var _shift := Vector3.ZERO   # from the recorded body to where this view is now (the blend in and out)

## null when the view's rig can't show a fall.
static func build(v, index: int):
	if v._skel == null or v.pose == null or FallTrack.BONES.any(func(b): return v._skel.find_bone(b) < 0):
		return null
	var out := new()
	out.view = v
	out.id = index
	out.active = false
	for b in FallTrack.BONES:
		out._bones.append(v._skel.find_bone(b))
	v._skel.add_child(out)
	return out

## Record this fall into `replay`, until he's back on his spot. Hit again on the way: the same track.
## Another replay (a new match) drops the one still recording: his rig may have stopped drawing (#889).
func record(replay) -> void:
	if _replay == replay:
		return
	stop()
	_replay = replay
	_track = {}
	_next = replay.frames.size()
	view._skel.skeleton_updated.connect(_record_drawn)

## Stop recording, if he is.
func stop() -> void:
	if _replay != null:
		view._skel.skeleton_updated.disconnect(_record_drawn)
		_replay = null

func _record_drawn() -> void:
	if not (view.is_falling() or view.chase_sim):   # done, or cut short by the next play or a replay
		stop()
		return
	var frame: int = _replay.frames.size() - 1
	if frame < _next:
		return
	_next = frame + 1
	if _track.is_empty():
		_track = FallTrack.start(id)
		_replay.falls.append(_track)
	elif frame - _track["at"][0] > FallTrack.LONGEST:   # no fall is this long; FallTrack.showing relies on it (#888)
		stop()
		return
	var sk: Skeleton3D = view._skel
	var places: Array[Vector3] = []
	var rots: Array[Quaternion] = []
	for b in _bones:
		rots.append(sk.get_bone_pose_rotation(b))
		if places.size() < FallTrack.JOINTS:
			places.append(sk.get_bone_pose_position(b))
	places[0] = sk.get_bone_pose_scale(_bones[0])
	var pelvis := sk.get_bone_global_pose(_bones[0])
	rots[0] = (_turn(sk) * pelvis.basis).get_rotation_quaternion()
	var ground: Vector3 = view.ground_position()
	FallTrack.add(_track, frame, {"ground": Vector2(ground.x, ground.z), "yaw": view.rotation.y,
		"pelvis": sk.global_transform * pelvis.origin, "secure": view.pose.secure, "places": places, "rots": rots})

## The skeleton's turn in the world, without the build's scale.
static func _turn(sk: Skeleton3D) -> Basis:
	return sk.global_basis.orthonormalized()

## Show `track` as of replay frame `t`. The sim moves a tackled carrier back to his forward
## progress as the fall starts, so on the way into the fall he goes from his last spot before it to
## the body, not to that progress spot. Out of it, he eases off what the jog back still had to go.
func show_fall(track: Dictionary, t: float, replay) -> void:
	_pose = FallTrack.sample(track, t)
	influence = smoothstep(0.0, 1.0, FallTrack.weight(track, t))
	active = true
	view.replay_falling = true
	if get_index() != view._skel.get_child_count() - 1:
		view._skel.move_child(self, -1)   # modifiers run in child order
	var at: PackedInt32Array = track["at"]
	var ground := Vector3(_pose["ground"].x, 0.0, _pose["ground"].y)
	if t < at[0]:
		if t > at[0] - 1:
			view.global_position = _spot(replay, at[0] - 1).lerp(ground, t - (at[0] - 1))
	elif t <= at[at.size() - 1]:
		view.global_position = ground
		view.rotation.y = _pose["yaw"]
	else:
		var left := ground - _spot(replay, at[at.size() - 1])
		if left.length() < NEAR:   # more: the next play cut his jog short
			view.global_position += left * influence
	_shift = view.global_position - ground

func _spot(replay, frame: int) -> Vector3:
	var at: Vector2 = replay.spot(id, frame)
	return Vector3(at.x, 0.0, -at.y)

## Back to the view's own pose.
func hide_fall() -> void:
	if active:
		active = false
		view.replay_falling = false
		view.pose.secure = 0.0

func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or _pose.is_empty():
		return
	var places: Array[Vector3] = _pose["places"]
	var rots: Array[Quaternion] = _pose["rots"]
	sk.set_bone_global_pose(_bones[0], Transform3D(_turn(sk).inverse() * hips(rots[0], places[0]),
		sk.global_transform.affine_inverse() * (_pose["pelvis"] + _shift)))
	for i in range(1, _bones.size()):
		sk.set_bone_pose_rotation(_bones[i], rots[i])
		if i < places.size():
			sk.set_bone_pose_position(_bones[i], places[i])
	view.pose.secure = _pose["secure"] * influence   # where player.gd ball_local seats the ball

## The hips' turn and scale. A file can hold a zero scale, which the skeleton can't pose.
static func hips(rot: Quaternion, scale: Vector3) -> Basis:
	return Basis(rot) * Basis.from_scale(scale.maxf(0.01))
