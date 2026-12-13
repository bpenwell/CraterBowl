extends RefCounted
## Keep billboard cues readable when several blocking pairs project to the same spot.

const GAP := 4.0

var _placed: Array[Rect2] = []

func arrange(labels: Array, camera: Camera3D) -> void:
	if camera == null:
		return
	if _placed.size() != labels.size():
		_placed.resize(labels.size())
	var count := 0
	for node in labels:
		var label: Label3D = node
		if not label.visible or camera.is_position_behind(label.global_position):
			continue
		var bounds := screen_bounds(label, camera)
		if not bounds.has_area():
			continue
		var top := clear_y(bounds, _placed, count)
		if top < bounds.position.y:
			var at := camera.unproject_position(label.global_position)
			at.y += top - bounds.position.y
			label.global_position = camera.project_position(at, -camera.to_local(label.global_position).z)
			bounds.position.y = top
		_placed[count] = bounds
		count += 1

## Project a billboard's width and height along the camera's axes.
static func screen_bounds(billboard: VisualInstance3D, camera: Camera3D) -> Rect2:
	var half := billboard.get_aabb().size * billboard.global_basis.get_scale() * 0.5
	var corner := camera.global_basis.x * half.x - camera.global_basis.y * half.y
	var start := camera.unproject_position(billboard.global_position - corner)
	var end := camera.unproject_position(billboard.global_position + corner)
	return Rect2(start, end - start)

## Only move up. Each pass clears at least one intersecting rectangle.
static func clear_y(bounds: Rect2, placed: Array[Rect2], count: int) -> float:
	for pass_index in count:
		var top := bounds.position.y
		for index in count:
			var previous := placed[index]
			if bounds.intersects(previous.grow(GAP)):
				top = minf(top, previous.position.y - bounds.size.y - GAP)
		if top == bounds.position.y:
			break
		bounds.position.y = top
	return bounds.position.y
