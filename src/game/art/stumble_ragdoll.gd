extends RefCounted
## Stumble phase 2 (#390), high quality only: while an athlete STUMBLEs, his spine, head and
## free arms go loose. A PhysicalBoneSimulator3D simulates them, and the pelvis and legs keep
## the clip as the anchor. Its `influence` rises with the stumble lean to at most MAX_INFLUENCE
## and eases back out, so the chest pitches on over the trip and the arms swing loose, then the
## pose hands back to the run. One simulator per athlete, built on his first stumble and kept
## (idle: `active` false, no cost); at most CAP run at once across the field. A ball arm stays
## out of the physics, so a tucked ball stays tucked. Low and medium keep the procedural lean
## alone (stumble_pose.gd). View-only: driven off stumble_pose's weight and clock, which follow
## the sim or the replay frame's bits, so replays take the same path.

const Rig := preload("res://src/game/art/ragdoll_rig.gd")
const Quality := preload("res://src/game/art/quality.gd")
const Athlete := preload("res://src/sim/athlete.gd")

## ragdoll_rig.gd rows. The pelvis is the animated anchor (never simulated). Arm limits are
## symmetric, as in the scratch prototype, which looked right; the influence cap halves them.
const BONES := [
	["pelvis", "spine_01", 0.13, 12.0, 0.0, 0.0, 0.0, 0.0],
	["spine_01", "spine_02", 0.12, 8.0, -10.0, 25.0, 10.0, 8.0],
	["spine_02", "spine_03", 0.13, 8.0, -10.0, 25.0, 10.0, 8.0],
	["spine_03", "neck_01", 0.15, 10.0, -10.0, 25.0, 10.0, 8.0],
	["Head", "", 0.12, 5.0, -35.0, 45.0, 25.0, 40.0],
	["upperarm_l", "lowerarm_l", 0.05, 2.5, -70.0, 70.0, 70.0, 30.0],
	["lowerarm_l", "hand_l", 0.045, 1.5, -60.0, 60.0, 0.0, 0.0],
	["upperarm_r", "lowerarm_r", 0.05, 2.5, -70.0, 70.0, 70.0, 30.0],
	["lowerarm_r", "hand_r", 0.045, 1.5, -60.0, 60.0, 0.0, 0.0],
]
const TRUNK := [&"spine_01", &"spine_02", &"spine_03", &"Head"]
const ARM_L := [&"upperarm_l", &"lowerarm_l"]
const ARM_R := [&"upperarm_r", &"lowerarm_r"]
const MAX_INFLUENCE := 0.5
const CAP := 2                  # simulators running at once, all athletes
const MAX_SPEED := 16.0         # yd/s, rad/s caps (ragdoll_rig.gd cap_speeds)
const MAX_SPIN := 14.0
## Forward-down impulse (mass x yd/s) on the upper chest at the trip, per yd/s of run: the
## chest carries on over the trip as the legs slow. The prototype's 30 forward, 15 down at 9.5 m/s.
const CHEST_SHOVE := Vector3(0.0, -1.6, 3.2)
## Wall-clock bound (s): the loose pose fades out over the last FADE of LIFE whatever the
## stumble clock does (a paused replay holds the lean, but the bodies would keep sagging).
const LIFE := 0.6
const FADE := 0.2
const TELEPORT := 1.0           # yd the view may move in one frame before the bodies are dropped

const GROUP := &"stumble_ragdoll"   # simulators running now (CAP); a freed view leaves it

var view                        # player.gd
var running := false
var t := 0.0                    # s since this one started
var _sim: PhysicalBoneSimulator3D
var _last := Vector3.ZERO      # the view's position last frame
var _vel := Vector3.ZERO       # the view's own velocity (live or replay alike), yd/s
var _pelvis: PhysicalBone3D
var _bodies := []              # the simulator's PhysicalBone3Ds (speed caps)

func _init(v) -> void:
	view = v
	# The SceneTree can tick between detaching the athlete and freeing its ragdoll.
	view.tree_exiting.connect(stop)

## Once per frame, after stumble_pose.follow (player.gd _process).
func update(delta: float) -> void:
	var sp = view.stumble
	var moved: Vector3 = view.global_position - _last
	_last = view.global_position
	if delta > 0.0 and moved.length() < TELEPORT:
		_vel = (moved / delta).limit_length(MAX_SPEED)   # a replay step or hitch can't spike it
	if running:
		t += delta
		if sp.weight <= 0.0 or t >= LIFE or moved.length() >= TELEPORT or view.is_falling():
			stop()
		else:
			_sim.influence = MAX_INFLUENCE * sp.weight * (1.0 - smoothstep(LIFE - FADE, LIFE, t))
	elif sp.tier == Athlete.Stumble.STUMBLE and sp.weight > 0.0 and sp.elapsed < sp.PEAK_T \
			and Quality.at_least("high") and not view.is_falling() and running_now(view.get_tree()) < CAP:
		start(sp.free_l > 0.5, sp.free_r > 0.5)

## Run the loose upper body (arms only where free). Builds the simulator the first time.
func start(left_arm := true, right_arm := true) -> void:
	var sk: Skeleton3D = view._skel
	if sk == null:
		return
	if _sim == null:
		_sim = PhysicalBoneSimulator3D.new()
		_sim.influence = 0.0
		sk.add_child(_sim)   # last: after athlete_pose and stumble_pose, so it loosens the leaned pose
		Rig.build(sk, _sim, BONES, 0)
		_bodies = _sim.get_children()
	var names: Array[StringName] = [&"pelvis"]   # pinned to the clip every tick (_pin), not free
	names.append_array(TRUNK)
	if left_arm:
		names.append_array(ARM_L)
	if right_arm:
		names.append_array(ARM_R)
	_sim.influence = 0.0
	_sim.active = true
	# An idle simulator leaves its bodies where they last were: put each on its bone first.
	for pb: PhysicalBone3D in _sim.get_children():
		var xf := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(pb.bone_name)) * pb.body_offset
		pb.global_transform = Transform3D(xf.basis.orthonormalized(), xf.origin)   # bodies take no scale (the rig is scaled)
	_sim.physical_bones_start_simulation(names)
	# Every body keeps the run it had; the chest takes the trip.
	var run := Vector3(_vel.x, 0.0, _vel.z)
	var fwd: Vector3 = run.normalized() if run.length() > 0.1 else -view.global_basis.z   # the model faces -Z
	var shove: Vector3 = (fwd * CHEST_SHOVE.z + Vector3.UP * CHEST_SHOVE.y) * maxf(run.length(), 4.0)
	for pb: PhysicalBone3D in _sim.get_children():
		if pb.bone_name == &"pelvis":
			_pelvis = pb
		if names.has(pb.bone_name):
			pb.linear_velocity = run
			pb.angular_velocity = Vector3.ZERO
			if pb.bone_name == &"spine_03":
				pb.apply_central_impulse(shove)
	running = true
	_sim.add_to_group(GROUP)
	t = 0.0
	view.get_tree().physics_frame.connect(_cap)

func stop() -> void:
	if not running:
		return
	running = false
	_sim.remove_from_group(GROUP)
	if view.get_tree().physics_frame.is_connected(_cap):
		view.get_tree().physics_frame.disconnect(_cap)
	_sim.physical_bones_stop_simulation()
	_sim.influence = 0.0
	_sim.active = false

## Simulators running across the field.
static func running_now(tree: SceneTree) -> int:
	return tree.get_node_count_in_group(GROUP)

## Each physics tick: the pelvis back on the clip's pose (orthonormal: a kinematic anchor would
## carry the rig's non-uniform scale into the joints and throw the chain), then the speed caps.
func _cap() -> void:
	if view.is_falling():
		return   # tackled: update() stops us before the fall's own ragdoll starts (its hit-stop)
	var sk: Skeleton3D = view._skel
	var xf := sk.global_transform * sk.get_bone_global_pose(sk.find_bone(&"pelvis")) * _pelvis.body_offset
	# The skeleton last updated a frame ago: lead it one tick so the anchor doesn't trail (#392 note).
	_pelvis.global_transform = Transform3D(xf.basis.orthonormalized(), xf.origin + _vel * view.get_physics_process_delta_time())
	_pelvis.linear_velocity = _vel
	_pelvis.angular_velocity = Vector3.ZERO
	Rig.cap_speeds(_bodies, MAX_SPEED, MAX_SPIN)
