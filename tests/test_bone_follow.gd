extends "res://tests/test_case.gd"
## #913: a player view's gear (helmet, numbers, pads, ball hand) follows its bones through
## src/game/art/bone_follow.gd, not BoneAttachment3D, whose own skeleton_updated disconnect misses
## in the official (GCC LTO) release templates and logged an engine ERROR per attachment. The editor
## binary can't show that error, so this asserts the swap; ./scripts/export.sh's boot check fails
## on the error itself. Every skeleton_updated connection the view makes must come off cleanly
## (test.sh fails on any engine ERROR: line): replay_fall.gd stop() twice, or with no recording.
## A replay reconfigured mid-fall is tests/flow/segments/replay_fall_reconfigure.gd.

const PlayerNode := preload("res://src/game/player.gd")
const Athlete := preload("res://src/sim/athlete.gd")
const ReplayFall := preload("res://src/game/art/replay_fall.gd")
const Replay := preload("res://src/sim/replay.gd")

func _view():
	var a = Athlete.new()
	a.role = 2
	var v = PlayerNode.new()
	v.setup(a, Color(0.8, 0.2, 0.2))
	v._ready()   # unit tests run before the tree processes; build the rig directly
	return v

func test_gear_follows_its_bones_without_bone_attachments() -> void:
	var v = _view()
	var sk: Skeleton3D = v._skel
	assert_true(sk != null, "the view has a rig")
	assert_eq(v.find_children("*", "BoneAttachment3D", true, false).size(), 0, "no BoneAttachment3D under the view")
	var head := sk.find_bone("Head")
	sk.set_bone_pose_rotation(head, Quaternion(Vector3.RIGHT, 0.7))
	sk.skeleton_updated.emit()
	for bone in ["Head", "spine_03", "hand_r"]:
		var node := sk.get_node_or_null(bone + "Bone") as Node3D
		assert_true(node != null and node.transform.is_equal_approx(sk.get_bone_global_pose(sk.find_bone(bone))),
			"%s gear sits on the drawn bone" % bone)
	v.free()

func test_replay_fall_unbinds_cleanly() -> void:
	var v = _view()
	var sk: Skeleton3D = v._skel
	var rf = ReplayFall.build(v, 0)
	var before := sk.skeleton_updated.get_connections().size()
	rf.stop()   # never recorded
	rf.record(Replay.new())
	rf.record(Replay.new())   # the next match's replay drops the old connection first (#889)
	assert_eq(sk.skeleton_updated.get_connections().size(), before + 1, "one recording connection")
	rf.stop()
	rf.stop()
	assert_eq(sk.skeleton_updated.get_connections().size(), before, "stopped: no connection left")
	v.free()
