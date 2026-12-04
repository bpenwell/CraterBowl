extends Node3D
## A goalpost that hides while the camera is past it looking back at the field (#272): backed
## up on your own 1, the follow camera sits behind the end line and the uprights would cut two
## bars through the play. Exact on the camera's z, so it only pops while the whole post is
## behind the lens; a camera past the posts looking outward (a field-goal replay) still sees them.

## World z sign pointing away from the field (field_art.gd's `dir`).
var outward := 1.0
## The post's field-side face is this far inside its origin (#673: the origin is the crossbar
## plane on the end line, and the upright flags, 0.25 m deep, reach furthest toward the field).
const INNER := 0.13

func _process(_delta: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var want := not blocks_view(cam.global_transform, global_position.z, outward)
	if visible != want:   # change-driven
		visible = want

## The camera is past the post at `post_z` and looks back at the field (forward = -basis.z).
static func blocks_view(cam: Transform3D, post_z: float, out: float) -> bool:
	return (cam.origin.z - post_z) * out > -INNER and cam.basis.z.z * out > 0.0
