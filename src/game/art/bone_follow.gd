extends Node3D
## Follows one bone of the Skeleton3D it hangs under, as BoneAttachment3D does (#913): the
## helmet, numbers and pads ride on these (athlete_dress.gd bone()).
##
## Not BoneAttachment3D because the official Godot 4.3 release export templates are built with
## GCC LTO, which breaks equality of the engine's own callable_mp callables
## (godotengine/godot#95512, #87804). BoneAttachment3D's disconnect from skeleton_updated then
## misses, and every one logged "Attempt to disconnect a nonexistent connection" as it left the
## tree, in exported builds only (the editor binary isn't LTO-built). A GDScript method callable
## compares by object and method name, so this one unbinds cleanly when it's freed.

var bone := -1
var _skel: Skeleton3D

func _init(skel: Skeleton3D, bone_name: String) -> void:
	name = bone_name + "Bone"
	bone = skel.find_bone(bone_name)
	_skel = skel
	# ponytail: connected for life, dropped when freed. A follower never changes skeleton.
	skel.skeleton_updated.connect(_follow)

## The pose that will be drawn: skeleton_updated runs after every modifier.
func _follow() -> void:
	transform = _skel.get_bone_global_pose(bone)
