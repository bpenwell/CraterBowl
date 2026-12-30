extends "res://tests/test_case.gd"
## #405: player.gd calls helpers for its gear and look (art/athlete_dress.gd), the pass release
## (throw_pose.gd), the prone clearance (prone_lift.gd) and the replay frame (replay_anim.gd place).
## These pin what the view shows through those calls, on the real rig, headless. The head look and
## catch math keep their cases in test_athlete_pose.gd, the clip picks theirs in test_view_celebrate.gd.

const PlayerNode := preload("res://src/game/player.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const Cos := preload("res://src/sim/cosmetics.gd")
const Replay := preload("res://src/sim/replay.gd")
const ThrowPose := preload("res://src/game/throw_pose.gd")
const ProneLift := preload("res://src/game/prone_lift.gd")
const BoneFollow := preload("res://src/game/art/bone_follow.gd")

func test_gear_numbers_and_look() -> void:
	var v = _view()
	assert_true(v.hand_r.get_parent() is BoneFollow and v.hand_r.get_parent().name == &"hand_rBone", "the ball hand rides hand_r")
	assert_true(v.hand_r.scale.is_equal_approx(Vector3.ONE / PlayerNode.MODEL_SCALE), "gear holders are sized in yards")
	var head = v._open_helmet.get_parent()
	while head != null and not head is BoneFollow:
		head = head.get_parent()
	assert_true(head != null and head.name == &"HeadBone", "the open helmet hangs on the Head bone")
	var chest = v._open_gear.get_parent()
	assert_true(chest.get_parent() is BoneFollow and chest.get_parent().name == &"spine_03Bone", "pads ride the chest")
	assert_eq(v._open_gear.get_child_count(), 2, "pads and neck roll")
	for part in v._open_gear.get_children():
		assert_eq(part.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "small gear casts no shadow")
	assert_true(v.number_front.get_parent() == chest and v.number_back.get_parent() == chest, "numbers on the chest")
	assert_true(v.number_front.position.z > 0.0 and v.number_back.position.z < 0.0 and is_equal_approx(v.number_back.rotation.y, PI), "front and back")
	assert_true(v._shadow.name == "BlobShadow" and v._shadow.get_parent() == v, "blob shadow under the view")
	assert_eq(v.number_text, str((v.athlete.id % 90) + 10), "default number from the athlete id")
	v.apply_look(Cos.DEFAULT_LOOK.merged({"number": 88, "trim": "ember"}, true))
	assert_eq(v.number_text, "88", "the look's number")
	assert_true(v.number_front.text == "88" and v.number_back.text == "88", "on both labels")
	var ember: Color = Cos.color_of("trim", "ember")
	assert_true(v.trim_color.is_equal_approx(ember) and v.trim_mat.albedo_color.is_equal_approx(ember), "trim color on the gear")
	assert_true(v.number_front.modulate.is_equal_approx(ember), "numbers in the trim color")
	v.set_opponent(true)
	assert_true(v.is_opponent and v._opponent_mesh.visible and not v.mesh_i.visible and not v._open_helmet.visible \
		and not v._open_gear.visible, "opponents wear their own uniform")
	v.set_opponent(false)
	assert_true(not v._opponent_mesh.visible and v.mesh_i.visible and v._open_helmet.visible and v._open_gear.visible, "and back")
	v.free()

func test_throw_release_faces_the_target_and_plays_the_release() -> void:
	var v = _view()
	var ball := Node3D.new()
	v.set_carry(ball)
	v.athlete.position = Vector2(10, 20)
	v.throw_release(Vector2(20, 20))   # straight to his left on the field (+x)
	assert_near(v._release_t, ThrowPose.THROW_TIME, 0.0001, "the release runs THROW_TIME")
	assert_true(v._aiming_throw(), "he squares up to the target")
	assert_near(v._throw_yaw, -PI / 2.0, 0.0001, "facing +x")
	assert_true(v.ball_node == null and v.pose.weight == 0.0, "the ball is gone and the clip plays untouched")
	assert_eq(v._cur, ThrowPose.THROW_CLIP, "the throw clip")
	var at: float = v.anim.get_animation(ThrowPose.THROW_CLIP).length * ThrowPose.THROW_FROM
	assert_near(v.anim.current_animation_position, at, 0.001, "from THROW_FROM of the clip")
	ThrowPose.start(v, 0.2, Vector2.ZERO)   # replayed 0.2 s in, nobody to face
	assert_near(v._release_t, ThrowPose.THROW_TIME - 0.2, 0.0001, "a replay starts the release part way")
	assert_true(not v._aiming_throw(), "no target: no squaring up")
	v.replay_flags = 0
	v._release_t = 0.0
	v.throw_release(Vector2(0, 0))
	assert_eq(v._release_t, 0.0, "a live throw doesn't animate a view showing a replay")
	ball.free()
	v.free()

func test_a_replay_frame_drives_the_view() -> void:
	var v = _view()
	var smp := {"jump": [0.2], "landed": [Vector2(0.1, 3.0)], "down": [Vector2(0.4, 1.0)], "vel": [Vector2(1, 2)],
		"moves": {0: {"name": "throw", "t": 0.1, "dir": Vector2(1, 0)}}, "evasions": {0: Vector2(0.3, 0.0)}}
	v.place_replay(Vector3(5, 0, -6), Replay.F_DIVING, smp, 0)
	assert_eq(v.replay_flags, Replay.F_DIVING, "the recorded flags")
	assert_near(v.replay_jump, 0.2, 0.0001, "the recorded jump")
	assert_true(v.replay_landed == Vector2(0.1, 3.0) and v.replay_down == Vector2(0.4, 1.0), "landing and time down")
	assert_eq(v.replay_vel, Vector3(1, 0, -2), "velocity in view axes")
	assert_eq(v.replay_evasion, Vector2(0.3, 0.0), "the evasion")
	assert_near(v._release_t, ThrowPose.THROW_TIME - 0.1, 0.0001, "the recorded throw, 0.1 s in")
	assert_true(v.target_position() == Vector3(5, 0, -6) and v.position == Vector3(5, 0, -6), "the first frame snaps to the spot")
	assert_near(v.rotation.y, -PI / 2.0, 0.0001, "facing the throw")
	v.place_replay(Vector3(5, 0, -6), 0)
	assert_true(v.replay_flags == 0 and v._release_t == 0.0 and v.replay_jump == 0.0, "no sample: standing, no jump or throw")
	v.sync()
	assert_eq(v.replay_flags, -1, "the next live tick takes the view back")
	v.free()

## The lying clip's lowest hand or head ends PRONE_TURF over the turf, however high the body
## already rides. Stub view and skeleton (unit tests run outside the tree, where world
## transforms aren't available), as test_line_pose.gd does for its clips.
func test_prone_clearance_keeps_hands_and_head_on_the_turf() -> void:
	var v := ProneView.new()
	v._skel.bones = {"hand_l": -0.2, "hand_r": -0.1, "Head": 0.3}   # skeleton-space heights: hands under the turf
	assert_near(ProneLift.under_turf(v), ProneLift.PRONE_TURF + 0.2, 0.0001, "lift the lowest hand to PRONE_TURF")
	v._prone_lift = 0.1   # the body already rides 0.1 up, and the skeleton with it
	v._skel.global_transform.origin.y = 0.1
	assert_near(ProneLift.under_turf(v), ProneLift.PRONE_TURF + 0.2, 0.0001, "the same total lift, not 0.1 more")
	ProneLift.raise(v)
	assert_near(v.body.position.y, ProneLift.PRONE_TURF + 0.2 - 0.1, 0.0001, "the skeleton update raises the body the rest of the way")
	assert_near(v._prone_lift, ProneLift.PRONE_TURF + 0.2, 0.0001, "and records the lift")
	v._skel.bones["hand_l"] = -0.4
	v._cur = "Idle"
	ProneLift.raise(v)
	assert_near(v._prone_lift, ProneLift.PRONE_TURF + 0.2, 0.0001, "only the prone clip is lifted")
	v._cur = v.PRONE_CLIP
	v.falling = true
	ProneLift.raise(v)
	assert_near(v._prone_lift, ProneLift.PRONE_TURF + 0.2, 0.0001, "nor a tackle fall (tackle_fall.gd owns the body)")
	v.falling = false
	v._skel.bones = {"hand_l": 0.8, "hand_r": 0.8, "Head": 1.7}   # standing: nothing under the turf
	v._skel.global_transform.origin.y = 0.0
	v._prone_lift = 0.0
	v._ground_bones.clear()
	ProneLift.update(v, Tick.DT)
	assert_near(v._prone_lift, ProneLift.PRONE_LIFT, 0.0001, "the prone clip rides at least PRONE_LIFT, at once")
	v._skel.bones = {"hand_r": -0.5}   # a missing bone (find_bone -1) is skipped
	v._skel.global_transform.origin.y = v._prone_lift
	v._ground_bones.clear()
	ProneLift.update(v, Tick.DT)
	assert_near(v._prone_lift, ProneLift.PRONE_TURF + 0.5, 0.0001, "a deeper pose lifts further, at once")
	var high: float = v._prone_lift
	v._cur = "Idle"
	ProneLift.update(v, Tick.DT)
	assert_true(v._prone_lift > 0.0 and v._prone_lift < high, "off the clip it eases down (%.3f)" % v._prone_lift)
	v.replay_flags = 0
	v.replay_held = true
	ProneLift.update(v, Tick.DT)
	assert_eq(v._prone_lift, 0.0, "a held replay frame snaps")

## The view fields prone_lift.gd reads (player.gd).
class ProneView:
	const PRONE_CLIP := PlayerNode.PRONE_CLIP
	var _cur := PRONE_CLIP
	var falling := false
	var replay_flags := -1
	var replay_held := false
	var _prone_lift := 0.0
	var _ground_bones: Array[int] = []
	var _skel := StubSkeleton.new()
	var body := StubBody.new()
	var global_position := Vector3.ZERO
	func is_falling() -> bool:
		return falling
	func settle_prone_lift(current: float, required: float, delta: float) -> float:
		return PlayerNode.settle_prone_lift(current, required, delta)

class StubBody:
	var position := Vector3.ZERO

## Bone heights (skeleton space) under a global transform.
class StubSkeleton:
	const NAMES := ["hand_l", "hand_r", "Head"]
	var global_transform := Transform3D()
	var bones := {}
	func find_bone(bone: String) -> int:
		return NAMES.find(bone) if bones.has(bone) else -1
	func get_bone_global_pose(i: int) -> Transform3D:
		return Transform3D(Basis(), Vector3(0.0, bones[NAMES[i]], 0.0))

func _view():
	var a = Athlete.new()
	a.id = 3
	a.role = Athlete.Role.QB
	var v = PlayerNode.new()
	v.setup(a, Color(0.8, 0.2, 0.2))
	v._ready()   # unit tests run before the tree processes; build the rig directly
	return v
